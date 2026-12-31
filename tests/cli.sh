#!/usr/bin/env bash
# Tests for the nixarchy-devenv CLI against a stub devenv (tests/stub/devenv).
#
#   tests/cli.sh path/to/bin/nixarchy-devenv
#
# Everything runs under one temp root with HOME and XDG_* pointed into it, so
# nothing here can touch the invoking user's projects or devenv trust data.
set -uo pipefail

cli=$(readlink -f "$1")
here=$(cd "$(dirname "$0")" && pwd)
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT

export HOME="$root/home" XDG_CONFIG_HOME="$root/home/.config" \
  XDG_DATA_HOME="$root/home/.local/share" XDG_STATE_HOME="$root/home/.local/state" \
  XDG_CACHE_HOME="$root/home/.cache" STUB_LOG="$root/stub.log"
unset DEVENV_HOME
mkdir -p "$HOME" "$XDG_DATA_HOME/devenv"
: >"$STUB_LOG"
# A PATH with only what the tests and the CLI need: never the invoking user's
# devenv or nix. "No devenv" has to mean no devenv, and nothing here may reach
# the network or the real trust database.
mkdir -p "$root/bin"
for c in bash env ls git cat grep sed jq mktemp readlink dirname rm mkdir mv sleep touch ln sort uniq wc sha256sum stat uname; do
  ln -s "$(command -v "$c")" "$root/bin/$c"
done
base_path="$root/bin"
export PATH="$base_path"
with_devenv() { PATH="$here/stub:$base_path" "$@"; }

pass=0
fail=0
ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); echo "FAIL: $*" >&2; }

# expect CODE DESCRIPTION -- COMMAND...
expect() {
  local want=$1 what=$2
  shift 3
  local got=0
  "$@" >"$root/out" 2>"$root/err" || got=$?
  if [ "$got" = "$want" ]; then ok; else
    bad "$what: exit $got, wanted $want"
    sed 's/^/    /' "$root/err" >&2
  fi
}

fresh() { local d; d=$(mktemp -d "$root/p.XXXX"); echo "$d"; }

# ---- templates ----------------------------------------------------------------

# Android is x86_64-only (its `systems`), so the built-in count is per machine.
builtin=26
[ "$(uname -m)" = x86_64 ] && builtin=27
expect 0 "templates --json" -- "$cli" templates --json
jq -e --argjson n "$builtin" 'length == $n and all(.[]; .id and .kind and .group and .label)' "$root/out" >/dev/null ||
  bad "templates: $builtin entries with id/kind/group/label"
if [ "$builtin" = 27 ]; then
  jq -e 'map(select(.id=="android"))[0].yaml == true and (map(select(.id=="python"))[0] | has("yaml") | not)' "$root/out" >/dev/null ||
    bad "templates: android carries yaml, python does not"
else
  jq -e 'map(select(.id=="android")) == []' "$root/out" >/dev/null || bad "templates: android hidden off x86_64"
fi
jq -e 'map(select(.id=="cloud"))[0] | .honours_git == false and (.providers|index("aws"))' "$root/out" >/dev/null ||
  bad "templates: cloud generator fields"
jq -e 'all(.[]; (.kind == "preset" and .secretPolicy == "agenix" and .secretScaffold == true) or (.kind == "generator" and .secretPolicy == "external-agenix") or (.kind == "scaffold" and .secretPolicy == "agenix" and .secretScaffold == true))' "$root/out" >/dev/null ||
  bad "templates: every entry declares a supported secret policy"
jq -e 'map(select(.id as $id | ["cpp", "go", "python", "rust"] | index($id))) | length == 4 and all(.[]; .secretScaffold == true)' "$root/out" >/dev/null ||
  bad "templates: language presets carry the secret scaffold"
jq -e 'map(select(.id as $id | ["frontend", "backend"] | index($id))) | length == 2 and all(.[]; .secretScaffold == true) and all(.[]; .group == "Web")' "$root/out" >/dev/null ||
  bad "templates: web presets carry the secret scaffold"
jq -e 'map(select(.id == "local-ai"))[0] | .group == "AI" and .shellPackages == ["pkgs.llama-cpp", "pkgs.nvtopPackages.full", "pkgs.pciutils", "pkgs.clinfo"]' "$root/out" >/dev/null ||
  bad "templates: local-ai package metadata"
jq -e 'map(select(.id == "ai-providers"))[0] | .group == "AI" and .shellPackages == ["pkgs.curl", "pkgs.jq"]' "$root/out" >/dev/null ||
  bad "templates: ai-providers package metadata"
jq -e 'map(select(.kind == "scaffold")) | length == 2 and all(.[]; .secretPolicy == "agenix" and .secretScaffold == true)' "$root/out" >/dev/null ||
  bad "templates: scaffold metadata and secret policy"
for provider in aws gcp azure; do
  jq -e --arg id "$provider" 'map(select(.id == $id))[0] | .providers == [$id] and .honours_git == false and .honours_allow == true' "$root/out" >/dev/null ||
    bad "templates: $provider is a single-provider generator"
done
expect 1 "templates without --json" -- "$cli" templates

mkdir -p "$XDG_CONFIG_HOME/nixarchy-devenv/templates/"{mine,Bad,python,broken}
for t in mine Bad python; do
  echo '{ }' >"$XDG_CONFIG_HOME/nixarchy-devenv/templates/$t/devenv.nix"
  echo '{"version":1,"label":"Mine","note":"n"}' >"$XDG_CONFIG_HOME/nixarchy-devenv/templates/$t/template.json"
done
echo '{ }' >"$XDG_CONFIG_HOME/nixarchy-devenv/templates/broken/devenv.nix"
echo 'not json' >"$XDG_CONFIG_HOME/nixarchy-devenv/templates/broken/template.json"
echo 'inputs: {}' >"$XDG_CONFIG_HOME/nixarchy-devenv/templates/mine/devenv.yaml"
expect 0 "templates with personal" -- "$cli" templates --json
jq -e --argjson n "$((builtin + 1))" 'length == $n and (map(select(.id=="mine"))[0].kind == "personal")' "$root/out" >/dev/null ||
  bad "personal: only 'mine' is added (Bad id, built-in collision, broken json skipped)"
grep -q "Bad" "$root/err" && grep -q "python" "$root/err" && grep -q "broken" "$root/err" ||
  bad "personal: each skip is warned about"

# Valid JSON, wrong version. This used to be dropped in silence: the filter's
# select() produces no output on a non-match and still exits 0, so the warning
# could never fire while its two neighbouring mistakes explained themselves.
mkdir -p "$XDG_CONFIG_HOME/nixarchy-devenv/templates/wrongver"
echo '{ }' >"$XDG_CONFIG_HOME/nixarchy-devenv/templates/wrongver/devenv.nix"
echo '{"version":2,"label":"Two"}' >"$XDG_CONFIG_HOME/nixarchy-devenv/templates/wrongver/template.json"
expect 0 "templates: a personal template that is not version 1" -- "$cli" templates --json
jq -e 'map(select(.id=="wrongver")) == []' "$root/out" >/dev/null ||
  bad "personal: a wrong version is dropped"
# One assertion, and it has to name both: the "not version 1" text alone also
# matches the malformed-JSON fixture, so grepping for it proves nothing here.
grep -q "wrongver.*not version 1" "$root/err" ||
  bad "personal: a wrong version says so by name, rather than vanishing"
rm -rf "$XDG_CONFIG_HOME/nixarchy-devenv/templates/wrongver"

# ---- dispatch -----------------------------------------------------------------

# The usage surface: bare invocation defaults to help, and an unknown command
# or option is a usage error rather than a silent no-op.
expect 0 "dispatch: no arguments is help" -- "$cli"
grep -q 'nixarchy-devenv' "$root/out" || bad "dispatch: bare invocation prints usage"
expect 0 "dispatch: help" -- "$cli" help
expect 0 "dispatch: -h" -- "$cli" -h
expect 0 "dispatch: --help" -- "$cli" --help
expect 1 "dispatch: an unknown command" -- "$cli" frobnicate
grep -q "unknown command" "$root/err" || bad "dispatch: an unknown command names itself"
expect 1 "dispatch: init, unknown option" -- "$cli" init --frobnicate python
expect 1 "dispatch: new, unknown option" -- "$cli" new --frobnicate --parent "$root" --name p python
expect 1 "dispatch: list, unknown argument" -- "$cli" list --json --frobnicate
expect 1 "dispatch: remove, unknown option" -- "$cli" remove --tier files --frobnicate /x

# ---- init ---------------------------------------------------------------------

d=$(fresh)
expect 0 "init python" -- with_devenv bash -c "cd '$d' && '$cli' init --no-git python"
grep -q 'languages.python = {' "$d/devenv.nix" || bad "init python: preset spliced"
grep -q '^  languages.python = {' "$d/devenv.nix" || bad "init python: indented two spaces"
! grep -q 'languages.rust' "$d/devenv.nix" || bad "init python: placeholder replaced"
[ -f "$d/secrets.nix" ] && [ -f "$d/secrets/.gitkeep" ] || bad "init python: secret scaffold files"
grep -q '^    secret-add = {' "$d/devenv.nix" && grep -q '^    secret-user-add = {' "$d/devenv.nix" ||
  bad "init python: secret helper scripts"
[ "$(grep -c '^    secret-add = {' "$d/devenv.nix")" = 1 ] || bad "init python: one secret scaffold"
grep -q 'NAME must match \^\[A-Z\]\[A-Z0-9_\]\*\$' "$d/devenv.nix" && grep -q 'invalid SSH public key' "$d/devenv.nix" ||
  bad "init python: secret refusal checks"
[ "$(cat "$d/.devenv-template")" = python ] || bad "init python: .devenv-template"
! grep -q "$d :: allow" "$STUB_LOG" || bad "init python: no allow unless asked"
[ ! -d "$d/.git" ] || bad "init --no-git: no repository"

dweb=$(fresh)
expect 0 "init frontend" -- with_devenv bash -c "cd '$dweb' && '$cli' init --no-git frontend"
grep -q '^  languages.typescript.enable = true;' "$dweb/devenv.nix" || bad "init frontend: TypeScript enabled"
grep -q '^  scripts.format = {' "$dweb/devenv.nix" && grep -q '^    packages = \[ pkgs.prettier \];' "$dweb/devenv.nix" ||
  bad "init frontend: formatter script package"
grep -q '^  scripts.lint = {' "$dweb/devenv.nix" && grep -q '^    packages = \[ pkgs.eslint \];' "$dweb/devenv.nix" ||
  bad "init frontend: linter script package"
[ "$(grep -c '^  packages = ' "$dweb/devenv.nix")" = 1 ] || bad "init frontend: duplicate top-level packages"
[ -f "$dweb/secrets.nix" ] && [ -f "$dweb/secrets/.gitkeep" ] || bad "init frontend: secret scaffold files"

dlegacy=$(fresh)
expect 0 "init node gets default secret policy" -- with_devenv bash -c "cd '$dlegacy' && '$cli' init --no-git node"
[ -f "$dlegacy/secrets.nix" ] && grep -q 'secret-rekey' "$dlegacy/devenv.nix" ||
  bad "init node: default secret scaffold"

# Without the placeholder line, the preset goes before the last `}` instead.
d2=$(fresh)
expect 0 "init python, fallback splice" -- with_devenv env STUB_INIT_NOPLACEHOLDER=1 bash -c "cd '$d2' && '$cli' init --no-git python"
[ "$(sed -n '$p' "$d2/devenv.nix")" = "}" ] &&
  sed -n '/packages = \[ pkgs.git \];/,$p' "$d2/devenv.nix" | grep -q '^  languages.python = {' ||
  bad "fallback splice: preset after the scaffold's lines and before its closing }"

expect 2 "init twice refuses" -- with_devenv bash -c "cd '$d' && '$cli' init python"
grep -q 'languages.python' "$root/err" || bad "refusal prints the lines to paste"

grep -q '^inputs:' "$d/devenv.yaml" && ! grep -q '^nixpkgs:' "$d/devenv.yaml" || bad "init python: devenv.yaml untouched"

# A preset with yaml: appended to devenv init's devenv.yaml, once, never twice.
if [ "$builtin" = 27 ]; then
  d=$(fresh)
  expect 0 "init android" -- with_devenv bash -c "cd '$d' && '$cli' init --no-git android"
  grep -q '^  android = {' "$d/devenv.nix" || bad "init android: lines spliced"
  [ "$(grep -c '^nixpkgs:' "$d/devenv.yaml")" = 1 ] && grep -q '^  allow_unfree: true$' "$d/devenv.yaml" ||
    bad "init android: one nixpkgs: key with allow_unfree"
  grep -q '^  nixpkgs:$' "$d/devenv.yaml" && grep -q 'url: github:cachix/devenv-nixpkgs/rolling' "$d/devenv.yaml" ||
    bad "init android: devenv init's own devenv.yaml kept"
  expect 2 "init android over a devenv.nix" -- with_devenv bash -c "cd '$d' && '$cli' init android"
  grep -q 'android = {' "$root/err" && grep -q 'and to devenv.yaml:' "$root/err" && grep -q 'allow_unfree: true' "$root/err" ||
    bad "init android refusal prints the lines and the yaml"
  d=$(fresh)
  expect 4 "init android when devenv.yaml has nixpkgs:" -- with_devenv env STUB_INIT_NIXPKGS=1 bash -c "cd '$d' && '$cli' init --no-git android"
  grep -q 'already has a nixpkgs: key' "$root/err" && grep -q 'allow_unfree: true' "$root/err" || bad "nixpkgs: refusal prints the keys"
  [ "$(grep -c '^nixpkgs:' "$d/devenv.yaml")" = 1 ] && ! grep -q '^  allow_unfree: true$' "$d/devenv.yaml" ||
    bad "nixpkgs: refusal writes no second key"
fi

dai=$(fresh)
expect 0 "init local-ai" -- with_devenv bash -c "cd '$dai' && '$cli' init --no-git local-ai"
grep -q '^  packages = \[ pkgs.git \] ++ \[ pkgs.llama-cpp pkgs.nvtopPackages.full pkgs.pciutils pkgs.clinfo \];' "$dai/devenv.nix" ||
  bad "init local-ai: shell packages rendered"
grep -q '^  languages.python = {' "$dai/devenv.nix" || bad "init local-ai: Python enabled"
grep -q '^  services.ollama.enable = true;' "$dai/devenv.nix" || bad "init local-ai: Ollama service enabled"

dai=$(fresh)
expect 0 "init ai-providers" -- with_devenv bash -c "cd '$dai' && '$cli' init --no-git ai-providers"
grep -q '^  packages = \[ pkgs.git \] ++ \[ pkgs.curl pkgs.jq \];' "$dai/devenv.nix" ||
  bad "init ai-providers: shell packages rendered"

dplugin=$(fresh)
expect 0 "init omarchy-plugin" -- bash -c "cd '$dplugin' && '$cli' init --no-git omarchy-plugin"
[ -f "$dplugin/manifest.json" ] && [ -f "$dplugin/BarWidget.qml" ] && [ -x "$dplugin/scripts/validate" ] ||
  bad "init omarchy-plugin: starter files"
[ -f "$dplugin/secrets.nix" ] && [ -f "$dplugin/secrets/.gitkeep" ] || bad "init omarchy-plugin: secret scaffold"
[ ! -d "$dplugin/.git" ] || bad "init omarchy-plugin: --no-git"

dnixos=$(fresh)
expect 0 "init nixos-config" -- bash -c "cd '$dnixos' && '$cli' init --no-git nixos-config"
[ -f "$dnixos/flake.nix" ] && [ -f "$dnixos/hosts/example/configuration.nix" ] && [ -x "$dnixos/scripts/validate" ] ||
  bad "init nixos-config: starter files"
grep -q 'agenix.nixosModules.default' "$dnixos/flake.nix" || bad "init nixos-config: agenix module"
[ -f "$dnixos/secrets.nix" ] && [ -f "$dnixos/secrets/.gitkeep" ] || bad "init nixos-config: secret scaffold"

dplugin=$(fresh)
expect 0 "init omarchy-plugin --allow" -- with_devenv bash -c "cd '$dplugin' && '$cli' init --allow --no-git omarchy-plugin"
grep -q "$dplugin :: allow" "$STUB_LOG" || bad "init omarchy-plugin --allow: devenv allow ran"

dplugin=$(fresh)
expect 1 "scaffold with providers" -- bash -c "cd '$dplugin' && '$cli' init omarchy-plugin aws"

d=$(fresh)
expect 0 "init --allow go" -- with_devenv bash -c "cd '$d' && '$cli' init --allow go"
grep -q "$d :: allow" "$STUB_LOG" || bad "init --allow: devenv allow ran"
[ -d "$d/.git" ] || bad "init: git init by default"

d=$(fresh)
expect 1 "unknown template" -- with_devenv bash -c "cd '$d' && '$cli' init nope"
expect 1 "preset with providers" -- with_devenv bash -c "cd '$d' && '$cli' init python aws"
expect 1 "generator without providers" -- with_devenv bash -c "cd '$d' && '$cli' init cloud"
expect 1 "generator bad provider" -- with_devenv bash -c "cd '$d' && '$cli' init cloud aws mars"
expect 1 "generator --no-git" -- with_devenv bash -c "cd '$d' && '$cli' init --no-git cloud aws"
d=$(fresh)
expect 3 "no devenv" -- bash -c "cd '$d' && '$cli' init python"
grep -q 'nixarchy-service-enable devenv' "$root/err" || bad "missing devenv names the enable line"
[ ! -e "$d/devenv.nix" ] || bad "failed inits leave nothing behind"

d=$(fresh)
expect 0 "init cloud aws gcp" -- with_devenv bash -c "cd '$d' && '$cli' init cloud aws gcp"
grep -q "nix --extra-experimental-features nix-command flakes run github:olafkfreund/cloud-projects-templates/[0-9a-f]\{40\} -- aws gcp" "$STUB_LOG" ||
  bad "generator: pinned flake run with the providers"
[ "$(cat "$d/.devenv-template")" = cloud ] || bad "generator: .devenv-template"

d=$(fresh)
expect 0 "init personal" -- bash -c "cd '$d' && '$cli' init --no-git mine"
[ -f "$d/devenv.nix" ] && [ -f "$d/devenv.yaml" ] || bad "personal: files copied"
[ -w "$d/devenv.nix" ] || bad "personal: copies are writable"

# A personal template whose devenv.yaml would land on one devenv init already
# wrote: the existing file is kept, never overwritten.
d=$(fresh)
printf 'inputs:\n  mine: kept\n' >"$d/devenv.yaml"
expect 0 "init personal keeps an existing devenv.yaml" -- bash -c "cd '$d' && '$cli' init --no-git mine"
grep -q 'kept' "$d/devenv.yaml" || bad "personal: an existing devenv.yaml is kept, not overwritten"

# The failure paths the stubs could not reach before.
d=$(fresh)
expect 4 "init: devenv init fails" -- \
  with_devenv env STUB_INIT_FAIL=1 bash -c "cd '$d' && '$cli' init --no-git python"
grep -q 'devenv init failed' "$root/err" || bad "init: a devenv init failure names itself"

d=$(fresh)
expect 4 "init: the generator fails" -- \
  with_devenv env STUB_RUN_FAIL=1 bash -c "cd '$d' && '$cli' init cloud aws"
grep -q "generator failed" "$root/err" || bad "generator: a failed run names itself"

# A generator needs nix as well as devenv. With only devenv reachable it is a
# missing-requirement refusal (3), not a crash.
devonly="$root/devenv-only"
mkdir -p "$devonly" && ln -sf "$here/stub/devenv" "$devonly/devenv"
d=$(fresh)
expect 3 "init: a generator without nix" -- \
  env PATH="$devonly:$base_path" bash -c "cd '$d' && '$cli' init cloud aws"
grep -qi 'nix' "$root/err" || bad "generator without nix: the refusal names nix"

# ---- new ----------------------------------------------------------------------

p=$(fresh)
expect 0 "new" -- with_devenv "$cli" new --no-git --parent "$p" --name app python
[ -f "$p/app/devenv.nix" ] || bad "new: project created"
expect 2 "new into existing" -- with_devenv "$cli" new --parent "$p" --name app python
expect 2 "new under missing parent" -- with_devenv "$cli" new --parent "$p/nope" --name x python
[ ! -e "$p/nope" ] || bad "new: a missing parent is not created unless asked"
expect 1 "new --make-parent, unknown template" -- with_devenv "$cli" new --make-parent --parent "$p/nope" --name x nope
[ ! -e "$p/nope" ] || bad "new --make-parent: a refusal creates nothing"
mkdir "$p/kept"
expect 1 "new --make-parent, extra argument" -- with_devenv "$cli" new --make-parent --parent "$p/kept/a/b" --name x python extra
[ ! -e "$p/kept/a" ] && [ -d "$p/kept" ] || bad "new --make-parent: a failed create removes only what it made"
expect 0 "new --make-parent" -- with_devenv "$cli" new --make-parent --no-git --parent "$p/made/deep" --name x python
[ -f "$p/made/deep/x/devenv.nix" ] || bad "new --make-parent: the parent and the project are created"
expect 0 "new --make-parent, parent exists" -- with_devenv "$cli" new --make-parent --no-git --parent "$p/made/deep" --name y python
: >"$p/file"
expect 4 "new --make-parent, parent is a file" -- with_devenv "$cli" new --make-parent --parent "$p/file" --name x python
expect 1 "new relative parent" -- with_devenv "$cli" new --parent rel --name x python
for n in '../x' 'a b' '..' '-x' 'a;b' '$(id)' ''; do
  expect 1 "new rejects name '$n'" -- with_devenv "$cli" new --parent "$p" --name "$n" python
done
mkdir -p "$HOME/src"
expect 0 "new with ~ parent" -- with_devenv "$cli" new --no-git --parent "~/src" --name t python
[ -f "$HOME/src/t/devenv.nix" ] || bad "new: ~ expands to HOME"
expect 3 "new without devenv cleans up" -- "$cli" new --parent "$p" --name gone python
[ ! -e "$p/gone" ] || bad "new: failed create removes its directory"
expect 1 "new unknown template creates nothing" -- with_devenv "$cli" new --parent "$p" --name nt nope
[ ! -e "$p/nt" ] || bad "new: unknown template creates no directory"

# ---- new --agents -------------------------------------------------------------

p=$(fresh)
[ -z "$(ls -A "$HOME/src/t" | grep -E '^(AGENTS.md|CLAUDE.md|\.mcp\.json|\.claude)$')" ] || bad "new without --agents: no agent files"
for t in python:Python go:Go rust:Rust react:JavaScript frontend:Web; do
  a="$p/${t%%:*}"
  expect 0 "new --agents ${t%%:*}" -- with_devenv "$cli" new --agents --no-git --parent "$p" --name "${t%%:*}" "${t%%:*}"
  grep -q '^# Working in this project' "$a/AGENTS.md" || bad "new --agents ${t%%:*}: shared rules"
  grep -q "^## ${t#*:}" "$a/AGENTS.md" || bad "new --agents ${t%%:*}: stack section"
  [ "$(cat "$a/CLAUDE.md")" = "@AGENTS.md" ] || bad "new --agents ${t%%:*}: CLAUDE.md"
  jq -e '.mcpServers.devenv | .command == "devenv" and .args == ["mcp"]' "$a/.mcp.json" >/dev/null || bad "new --agents ${t%%:*}: .mcp.json"
  grep -q '^name: devenv$' "$a/.claude/skills/devenv/SKILL.md" || bad "new --agents ${t%%:*}: skill"
  [ -w "$a/AGENTS.md" ] || bad "new --agents ${t%%:*}: files are writable"
done

# mine is the personal template the init tests made.
for t in java cloud omarchy-plugin mine; do
  expect 1 "new --agents refused for $t" -- with_devenv "$cli" new --agents --parent "$p" --name "no-$t" "$t"
  grep -q 'no agent files' "$root/err" || bad "new --agents $t: says why"
  [ ! -e "$p/no-$t" ] || bad "new --agents $t: creates no directory"
done

d=$(fresh)
expect 1 "init --agents refused" -- with_devenv bash -c "cd '$d' && '$cli' init --agents python"
[ -z "$(ls -A "$d")" ] || bad "init --agents: writes nothing"

mkdir "$p/there" && echo mine >"$p/there/AGENTS.md"
expect 2 "new --agents into existing" -- with_devenv "$cli" new --agents --parent "$p" --name there python
[ "$(cat "$p/there/AGENTS.md")" = mine ] || bad "new --agents into existing: content kept"

expect 4 "new --agents, init wrote AGENTS.md" -- with_devenv env STUB_INIT_AGENTS=1 "$cli" new --agents --parent "$p" --name clash python
grep -q 'could not write AGENTS.md' "$root/err" || bad "new --agents clash: names the file"
[ ! -e "$p/clash" ] || bad "new --agents clash: removes its directory"
expect 4 "new --allow --agents, init wrote AGENTS.md" -- with_devenv env STUB_INIT_AGENTS=1 "$cli" new --allow --agents --parent "$p" --name clash2 python
! grep -q "/clash2 :: allow" "$STUB_LOG" || bad "new --allow --agents clash: never allows a failed create"
expect 0 "new --allow --agents" -- with_devenv "$cli" new --allow --agents --no-git --parent "$p" --name allowed python
grep -q "/allowed :: allow" "$STUB_LOG" || bad "new --allow --agents: allows"
out=$(fresh)
expect 4 "new --agents, .claude is a symlink" -- with_devenv env STUB_INIT_CLAUDE_LINK="$out" "$cli" new --agents --parent "$p" --name linked python
[ -z "$(ls -A "$out")" ] || bad "new --agents, .claude is a symlink: nothing written outside the project"

# ---- list ---------------------------------------------------------------------

L=$(fresh)
mkdir -p "$L/a" "$L/a/nested" "$L/deep/1/2/3" "$L/b/node_modules/x" "$L/b/.git/y" "$L/real" "$L/sp ace"
for d in a a/nested deep/1/2/3 b/node_modules/x b/.git/y real "sp ace"; do echo '{ }' >"$L/$d/devenv.nix"; done
ln -s "$L/real" "$L/link"
echo python >"$L/a/.devenv-template"
echo '../../etc' >"$L/real/.devenv-template"
printf '{ ... }:\n{\n  processes.web.exec = "x";\n}\n' >"$L/a/nested/devenv.nix"
printf '{ ... }:\n{\n  # processes.web.exec = "x";\n}\n' >"$L/real/devenv.nix"
touch "$L/a/devenv.lock"
O=$(fresh)
mkdir -p "$O/outside"
echo '{ }' >"$O/outside/devenv.nix"
# Bound with `devenv --from`: no devenv.nix of their own.
mkdir -p "$O/bound" "$L/boundlocal" "$L/a/boundbelow" "$O/badfrom"
touch "$O/bound/devenv.lock"
echo '{ }' >"$L/boundlocal/devenv.nix"

allowed="$XDG_DATA_HOME/devenv/allowed"
{
  echo "{\"path\":\"$L/a\"}"
  echo "{\"path\":\"$O/outside\"}"
  echo "{\"path\":\"$root/gone\"}"
  echo 'not json'
  echo '{"path":42}'
  echo "{\"path\":\"$L/a\""
  echo "{\"path\":\"$O/bound\",\"from\":\"github:org/env?dir=x\",\"profiles\":[\"backend\"]}"
  echo "{\"path\":\"$L/boundlocal\",\"from\":\"github:org/env\"}"
  echo "{\"path\":\"$L/a/boundbelow\",\"from\":\"github:org/env\"}"
  echo "{\"path\":\"$root/boundgone\",\"from\":\"github:org/env\"}"
  echo "{\"path\":\"$O/badfrom\",\"from\":42}"
} >"$allowed"
before=$(sha256sum "$allowed")

expect 0 "list" -- "$cli" list --json --root "$L" --root "$root/missing"
out="$root/out"
paths() { jq -r '.rows[].path' "$out" | sort; }
paths | grep -qxF "$L/a" || bad "list: a"
paths | grep -qxF "$L/a/nested" || bad "list: nested project is its own row"
paths | grep -qxF "$L/sp ace" || bad "list: path with a space"
paths | grep -qxF "$L/real" || bad "list: real"
! paths | grep -q "/link$" || bad "list: symlink not followed"
! paths | grep -q "deep/1/2/3" || bad "list: depth limit"
! paths | grep -q "node_modules\|\.git" || bad "list: pruned directories"
paths | grep -qxF "$O/outside" || bad "list: allowed path outside the roots is listed"
! paths | grep -q "/gone" || bad "list: dead allow entry hidden"
[ "$(paths | sort | uniq -d | wc -l)" = 0 ] || bad "list: no duplicates"
jq -e '.skipped == 3' "$out" >/dev/null || bad "list: 3 malformed allow lines counted, got $(jq .skipped "$out")"
jq -e '.warnings | length == 1 and (.[0] | test("missing"))' "$out" >/dev/null || bad "list: missing root warned"
row() { jq -c --arg p "$1" '.rows[] | select(.path == $p)' "$out"; }
row "$L/a" | jq -e '.allowed and .lockfile and .template == "python" and (.hasProcesses | not) and (.ident|test("^[0-9]+:[0-9]+$"))' >/dev/null || bad "list: row a fields"
row "$L/real" | jq -e '(.allowed | not) and (.lockfile | not) and .template == "custom" and (.hasProcesses | not)' >/dev/null || bad "list: bad .devenv-template is custom, commented processes ignored"
row "$L/a/nested" | jq -e '.hasProcesses' >/dev/null || bad "list: hasProcesses"
row "$L/a" | jq -e '.from == "" and .profiles == []' >/dev/null || bad "list: local rows have an empty from"
row "$O/bound" | jq -e '.allowed and .template == "custom" and .hasProcesses and .lockfile and .from == "github:org/env?dir=x" and .profiles == ["backend"] and (.ident|test("^[0-9]+:[0-9]+$"))' >/dev/null || bad "list: bound row fields"
[ "$(paths | grep -cxF "$L/boundlocal")" = 1 ] || bad "list: a bound directory with its own devenv.nix is one row"
row "$L/boundlocal" | jq -e '.from == ""' >/dev/null || bad "list: its own devenv.nix wins over the binding"
! paths | grep -q "/boundbelow$" || bad "list: a binding below a local project is shadowed"
! paths | grep -q "/boundgone$" || bad "list: a dead binding is hidden"
! paths | grep -q "/badfrom$" || bad "list: a non-string from is not a binding"
[ "$before" = "$(sha256sum "$allowed")" ] || bad "list: allow file unchanged"

expect 0 "list with DEVENV_HOME" -- env DEVENV_HOME="$root/dh" "$cli" list --json
jq -e '.rows == [] and .skipped == 0' "$out" >/dev/null || bad "list: DEVENV_HOME replaces the XDG allow file"
mkdir -p "$root/xdg2/devenv" && echo "{\"path\":\"$O/outside\"}" >"$root/xdg2/devenv/allowed"
expect 0 "list with XDG_DATA_HOME" -- env XDG_DATA_HOME="$root/xdg2" "$cli" list --json
jq -e '.rows | length == 1' "$out" >/dev/null || bad "list: XDG_DATA_HOME honoured"
# A root that is itself a symlink is followed; nothing below it is.
ln -s "$L" "$root/linkroot"
expect 0 "list via a symlinked root" -- "$cli" list --json --root "$root/linkroot"
jq -r '.rows[].path' "$out" | grep -qxF "$L/a" || bad "list: a symlinked root is followed, rows are canonical"
jq -e --arg l "$L" '.roots == [$l]' "$out" >/dev/null || bad "list: roots reported canonically"
jq -e --arg l "$L" --arg g "$root/linkroot" '.rootMap == [{given: $g, canonical: $l}]' "$out" >/dev/null || bad "list: rootMap pairs the given root with its canonical path"
! jq -r '.rows[].path' "$out" | grep -q "/link$" || bad "list: symlinks below a root still not followed"
expect 1 "list without --json" -- "$cli" list

# ---- status -------------------------------------------------------------------

S=$(fresh)
expect 0 "status running" -- with_devenv env STUB_PROCESSES=running "$cli" status --json "$S"
jq -e '.state == "running" and (.processes | map(.name) == ["web","db"])' "$root/out" >/dev/null || bad "status: running parsed"
expect 0 "status: progress only, exit 0" -- with_devenv env STUB_PROCESSES=noise "$cli" status --json "$S"
jq -e '.state == "unknown"' "$root/out" >/dev/null || bad "status: exit 0 with no process rows is unknown"
expect 0 "status stopped" -- with_devenv env STUB_PROCESSES=stopped "$cli" status --json "$S"
jq -e '.state == "stopped"' "$root/out" >/dev/null || bad "status: stopped"
# devenv gives two different "not running" answers, and only one of them means
# stopped. A clean shutdown says so; a manager that died without cleaning up
# leaves its socket behind and the connection is refused, which says nothing
# about what is running -- so it has to be unknown, and unknown refuses removal.
expect 0 "status: a crashed manager is unknown, not stopped" -- \
  with_devenv env STUB_PROCESSES=crashed "$cli" status --json "$S"
jq -e '.state == "unknown" and (.processes == [])' "$root/out" >/dev/null ||
  bad "status: a refused connection is unknown, never stopped"
jq -e '.detail | test("Connection refused")' "$root/out" >/dev/null ||
  bad "status: the reason reaches the caller"

expect 0 "status: a row with no restart count" -- with_devenv env STUB_PROCESSES=malformed "$cli" status --json "$S"
jq -e '.state == "unknown" and (.processes == [])' "$root/out" >/dev/null ||
  bad "status: a line carrying restarts: with no number is unknown, never running"
# A process that listens on a port has the ports on its row (#75).
expect 0 "status: rows with ports" -- with_devenv env STUB_PROCESSES=ports "$cli" status --json "$S"
jq -e '.state == "running" and (.processes == [{name: "ollama", status: "ready"}, {name: "proxy", status: "ready"}])' "$root/out" >/dev/null ||
  bad "status: a process with ports is running"
for kind in badports nocomma dangling trailing; do
  expect 0 "status: $kind" -- with_devenv env STUB_PROCESSES=$kind "$cli" status --json "$S"
  jq -e '.state == "unknown" and (.processes == [])' "$root/out" >/dev/null || bad "status: $kind is unknown, never running"
done
expect 0 "status hang" -- with_devenv env STUB_PROCESSES=hang NIXARCHY_DEVENV_STATUS_TIMEOUT=1 "$cli" status --json "$S"
jq -e '.state == "unknown"' "$root/out" >/dev/null || bad "status: a hang is unknown"
expect 0 "status fail" -- with_devenv env STUB_PROCESSES=fail "$cli" status --json "$S"
jq -e '.state == "unknown"' "$root/out" >/dev/null || bad "status: an error is unknown"
expect 0 "status without devenv" -- "$cli" status --json "$S"
jq -e '.state == "unknown" and .devenv == false' "$root/out" >/dev/null || bad "status: no devenv"
expect 2 "status of missing dir" -- "$cli" status --json "$root/nope"

# #21: devenv's scaffold with neither the placeholder nor a closing brace at
# column zero. The splice has nowhere inside the attrset to land, so init
# refuses with the lines to paste rather than underflowing into a broken sed
# and leaving a half-written file behind.
d3=$(fresh)
expect 4 "init: a scaffold the splice cannot land in" -- \
  with_devenv env STUB_INIT_NO_BRACE=1 bash -c "cd '$d3' && '$cli' init --no-git python"
grep -q 'by hand' "$root/err" || bad "init: no-brace scaffold names the lines to paste"
grep -q 'languages.python' "$root/err" || bad "init: no-brace scaffold prints the preset"
grep -q 'languages.python' "$d3/devenv.nix" && bad "init: no-brace scaffold leaves devenv.nix unspliced"
[ -f "$d3/devenv.nix" ] || bad "init: no-brace scaffold keeps what devenv init wrote"
# `new` cleans up after itself: the partial directory goes.
d4=$(fresh)
expect 4 "new: a scaffold the splice cannot land in" -- \
  with_devenv env STUB_INIT_NO_BRACE=1 "$cli" new --parent "$d4" --name proj --no-git python
[ ! -e "$d4/proj" ] || bad "new: the partial directory is removed"

# ---- remove -------------------------------------------------------------------

R=$(fresh)
mkdir -p "$R/root"
# $2 is how .devenv is made: a real directory (the default) or a symlink to
# one outside the project, which removal must unlink rather than follow.
mkproj() {
  local d="$R/root/$1" kind=${2:-dir}
  mkdir -p "$d/src"
  if [ "$kind" = symlink ]; then
    mkdir -p "$R/elsewhere/$1/state/db"
    echo data >"$R/elsewhere/$1/state/db/x"
    ln -s "$R/elsewhere/$1" "$d/.devenv"
  else
    mkdir -p "$d/.devenv/state/db" "$d/.devenv/profile"
  fi
  echo '{ }' >"$d/devenv.nix"; echo 'inputs: {}' >"$d/devenv.yaml"; echo '{}' >"$d/devenv.lock"
  echo python >"$d/.devenv-template"; echo code >"$d/src/main.py"
  [ "$kind" = symlink ] || echo data >"$d/.devenv/state/db/x"
  echo 'use devenv' >"$d/.envrc"
  echo "$d"
}
ident_of() { stat -c '%d:%i' -- "$1"; }
rm_cli() { with_devenv "$cli" remove "$@"; }
untouched() { [ -f "$1/devenv.nix" ] && [ -f "$1/src/main.py" ] && [ -f "$1/.devenv/state/db/x" ] || bad "$2: nothing may be deleted"; }

p=$(mkproj a)
d=$(ident_of "$p")
expect 1 "remove: bad tier" -- rm_cli --tier all --confirm "$p" --ident "$d" --root "$R/root" "$p"
expect 1 "remove: no --ident" -- rm_cli --tier files --confirm "$p" "$p"
expect 2 "remove: confirm mismatch" -- rm_cli --tier files --confirm "$p/" --ident "$d" --root "$R/root" "$p"; untouched "$p" "confirm mismatch"
ln -s "$p" "$R/alias"
expect 2 "remove: symlinked dir" -- rm_cli --tier folder --confirm "$R/alias" --ident "$d" --root "$R/root" "$R/alias"; untouched "$p" "symlink"
expect 2 "remove: HOME" -- rm_cli --tier folder --confirm "$HOME" --ident "$(ident_of "$HOME")" --root "$R/root" "$HOME"
expect 2 "remove: a root" -- rm_cli --tier folder --confirm "$R/root" --ident "$(ident_of "$R/root")" --root "$R/root" "$R/root"
echo '{ }' >"$R/devenv.nix"
expect 2 "remove: a root's parent" -- rm_cli --tier folder --confirm "$R" --ident "$(ident_of "$R")" --root "$R/root" "$R"
[ -d "$R/root" ] || bad "remove: a root's parent: nothing may be deleted"
ln -s "$R/root" "$R/rootlink"
expect 2 "remove: a root given as a symlink" -- rm_cli --tier folder --confirm "$R" --ident "$(ident_of "$R")" --root "$R/rootlink" "$R"
expect 1 "remove: malformed --ident" -- rm_cli --tier files --confirm "$p" --ident 999999 --root "$R/root" "$p"; untouched "$p" "malformed ident"
# #10: the root guard is what keeps a removal off a project root, so a call
# that arrives without one is refused rather than run unguarded. Both routes
# of the original defect: no --root at all (the plugin sent none), and an
# empty --root value (cmd_list refuses this; cmd_remove used to accept and
# silently drop it).
expect 1 "remove: no --root at all" -- rm_cli --tier folder --confirm "$p" --ident "$d" "$p"
untouched "$p" "no --root"
expect 1 "remove: an empty --root" -- rm_cli --tier folder --confirm "$p" --ident "$d" --root "" "$p"
untouched "$p" "empty --root"
# A root that cannot be resolved -- a drive that is not mounted -- is a
# refusal, not a root quietly dropped from the guard.
expect 2 "remove: an unresolvable root" -- \
  rm_cli --tier folder --confirm "$p" --ident "$d" --root "$R/root" --root /definitely/not/mounted "$p"
untouched "$p" "unresolvable root"

expect 2 "remove: ident mismatch" -- rm_cli --tier files --confirm "$p" --ident 999999:1 --root "$R/root" "$p"; untouched "$p" "ident mismatch"
# The reproduction for #9. A device number identifies the filesystem, not the
# directory, so every project on one disk shares it: confirm a removal for one
# project, have another moved into its place, and the old check passed. The
# inode differs, so this must refuse.
swapA=$(mkproj swapa)
swapB=$(mkproj swapb)
swapI=$(ident_of "$swapA")
mv "$swapA" "$swapA.gone" && mv "$swapB" "$swapA"
expect 2 "remove: the directory was replaced since it was listed" -- \
  rm_cli --tier folder --confirm "$swapA" --ident "$swapI" --root "$R/root" "$swapA"
untouched "$swapA" "replaced directory"

# AGENTS.md: every refusal has a filesystem test. These four had none. All
# behave correctly; the tests are what stops a refactor changing them quietly.
s=$(mktemp -d "$R/root/s.XXXX")
ln -s /nonexistent-target "$s/devenv.nix"
expect 2 "remove: devenv.nix is a symlink" -- \
  rm_cli --tier files --confirm "$s" --ident "$(ident_of "$s")" --root "$R/root" "$s"
grep -q "has no devenv.nix of its own" "$root/err" || bad "remove: devenv.nix symlink names the refusal"
[ -L "$s/devenv.nix" ] || bad "remove: devenv.nix symlink: the link itself untouched"

expect 2 "remove: the target contains HOME" -- \
  rm_cli --tier files --confirm "$root" --ident "$(ident_of "$root")" --root "$R/root" "$root"
grep -q "contains your home directory" "$root/err" || bad "remove: a target containing HOME names the refusal"

missing="$R/root/does-not-exist-$$"
expect 2 "remove: the target does not exist" -- \
  rm_cli --tier files --confirm "$missing" --ident 0:0 --root "$R/root" "$missing"
grep -q "does not exist" "$root/err" || bad "remove: a missing target names the refusal"

# Safe: [ "$dir" != / ] is checked before the roots, the devenv.nix test, the
# status call and the revoke, so nothing runs against / beyond two stats.
expect 2 "remove: the target is /" -- \
  rm_cli --tier folder --confirm / --ident "$(ident_of /)" --root "$R/root" /
grep -q "refused: /\." "$root/err" || bad "remove: / names the refusal"

mkdir -p "$R/root/plain"
expect 2 "remove: no devenv.nix" -- rm_cli --tier folder --confirm "$R/root/plain" --ident "$d" --root "$R/root" "$R/root/plain"
# A bound directory (`devenv --from`) has no devenv.nix of its own: every
# deleting tier refuses, and its state stays.
B=$(fresh)
mkdir -p "$B/bound/.devenv/state/db" && echo data >"$B/bound/.devenv/state/db/x" && touch "$B/bound/devenv.lock"
for t in files state folder; do
  expect 2 "remove: bound, tier $t" -- rm_cli --tier "$t" --confirm "$B/bound" --ident "$(ident_of "$B/bound")" --root "$R/root" "$B/bound"
  [ -f "$B/bound/.devenv/state/db/x" ] && [ -f "$B/bound/devenv.lock" ] || bad "remove: bound, tier $t: nothing may be deleted"
done
[ -d "$R/root/plain" ] || bad "remove: no devenv.nix: nothing may be deleted"
expect 2 "remove: running" -- with_devenv env STUB_PROCESSES=running "$cli" remove --tier files --confirm "$p" --ident "$d" --root "$R/root" "$p"
untouched "$p" "running"
expect 2 "remove: running with ports" -- with_devenv env STUB_PROCESSES=ports "$cli" remove --tier files --confirm "$p" --ident "$d" --root "$R/root" "$p"
untouched "$p" "running with ports"
expect 2 "remove: unknown" -- with_devenv env STUB_PROCESSES=hang NIXARCHY_DEVENV_STATUS_TIMEOUT=1 "$cli" remove --tier files --confirm "$p" --ident "$d" --root "$R/root" "$p"
untouched "$p" "unknown"
expect 2 "remove: a crashed manager" -- with_devenv env STUB_PROCESSES=crashed "$cli" remove --tier files --confirm "$p" --ident "$d" --root "$R/root" "$p"
untouched "$p" "crashed manager"
grep -q 'socket is still there' "$root/err" ||
  bad "remove: a crashed manager says why it cannot tell"
grep -q 'devenv up -d' "$root/err" ||
  bad "remove: a crashed manager says what clears it"
# The ordinary unknown -- a timeout -- has no stale socket, so it must not
# offer a remedy that would not help.
expect 2 "remove: a hang says nothing about sockets" -- with_devenv env STUB_PROCESSES=hang NIXARCHY_DEVENV_STATUS_TIMEOUT=1 "$cli" remove --tier files --confirm "$p" --ident "$d" --root "$R/root" "$p"
grep -q 'socket is still there' "$root/err" &&
  bad "remove: a timeout must not claim a stale socket"

# #11: the checks used to run once, up front, and were then separated from the
# delete by a devenv processes list under a ten-second timeout and a devenv
# revoke. These two swap the target inside that window. The stub sleeps three
# seconds; the swap lands after one. Neither asserts on timing -- only that the
# removal refused and the tree is intact.
W=$(fresh)
wp=$(mkproj winA); wq=$(mkproj winB); wi=$(ident_of "$wp")
with_devenv env STUB_PROCESSES=slow "$cli" remove --tier folder --confirm "$wp" \
  --ident "$wi" --root "$R/root" "$wp" >"$root/out" 2>"$root/err" &
wpid=$!
sleep 1; rm -rf "$wp"; mv "$wq" "$wp"
wait "$wpid" && wrc=0 || wrc=$?
[ "$wrc" = 2 ] || bad "remove: swapped inside the window: exit $wrc, wanted 2"
pass=$((pass + 1))
[ -f "$wp/devenv.nix" ] || bad "remove: swapped inside the window: nothing may be deleted"
grep -q 'devenv allow' "$root/err" || bad "remove: swapped inside the window: the revoke is announced"
grep -q "$wp :: revoke" "$STUB_LOG" || bad "remove: swapped inside the window: revoke ran"

# The same window, but an ancestor is replaced rather than the target itself.
# This is the canonical-path check being re-run, not the identity check.
ap=$(mkproj ancA)
mkdir -p "$W/other/ancA" && echo '{ }' >"$W/other/ancA/devenv.nix"
ai=$(ident_of "$ap")
with_devenv env STUB_PROCESSES=slow "$cli" remove --tier folder --confirm "$ap" \
  --ident "$ai" --root "$R/root" "$ap" >"$root/out" 2>"$root/err" &
apid=$!
sleep 1; mv "$R/root" "$R/root.real"; ln -s "$W/other" "$R/root"
wait "$apid" && arc=0 || arc=$?
rm -f "$R/root"; mv "$R/root.real" "$R/root"
[ "$arc" = 2 ] || bad "remove: an ancestor swapped for a symlink: exit $arc, wanted 2"
pass=$((pass + 1))
[ -f "$ap/devenv.nix" ] || bad "remove: an ancestor swapped: the target may not be deleted"
[ -f "$W/other/ancA/devenv.nix" ] || bad "remove: an ancestor swapped: the other tree may not be touched"

: >"$STUB_LOG"
expect 0 "remove: files" -- rm_cli --tier files --confirm "$p" --ident "$d" --root "$R/root" "$p"
[ ! -e "$p/devenv.nix" ] && [ ! -e "$p/devenv.yaml" ] && [ ! -e "$p/devenv.lock" ] && [ ! -e "$p/.devenv-template" ] || bad "files: devenv files gone"
[ -f "$p/.devenv/state/db/x" ] || bad "files: .devenv/state kept"
[ ! -e "$p/.devenv/profile" ] || bad "files: the rest of .devenv gone"
[ -f "$p/src/main.py" ] && [ -f "$p/.envrc" ] || bad "files: code and .envrc kept"
grep -q "$p :: revoke" "$STUB_LOG" || bad "files: revoked"

# .devenv as a symlink to a directory outside the project: the link goes, the
# tree it points at is not followed and not deleted.
sl=$(mkproj slink symlink)
expect 0 "remove: .devenv is a symlink" -- \
  rm_cli --tier files --confirm "$sl" --ident "$(ident_of "$sl")" --root "$R/root" "$sl"
[ ! -e "$sl/.devenv" ] || bad "remove: a .devenv symlink is unlinked"
[ -f "$R/elsewhere/slink/state/db/x" ] || bad "remove: a .devenv symlink is not followed"
[ -f "$sl/src/main.py" ] || bad "remove: a .devenv symlink: the code is kept"

# devenv revoke failing mid-remove is reported and does not stop the removal:
# the files still go, because revoke failing leaves the directory allowed, not
# undeletable.
rf=$(mkproj revokefail)
: >"$STUB_LOG"
expect 0 "remove: devenv revoke fails" -- \
  with_devenv env STUB_REVOKE_FAIL=1 "$cli" remove --tier files --confirm "$rf" \
    --ident "$(ident_of "$rf")" --root "$R/root" "$rf"
grep -q 'revoke failed; continuing' "$root/err" || bad "remove: a failed revoke is reported"
grep -q "$rf :: revoke" "$STUB_LOG" || bad "remove: a failed revoke was still attempted"
[ ! -e "$rf/devenv.nix" ] || bad "remove: a failed revoke does not stop the removal"

p=$(mkproj b)
expect 0 "remove: state" -- rm_cli --tier state --confirm "$p" --ident "$(ident_of "$p")" --root "$R/root" "$p"
[ ! -e "$p/.devenv" ] && [ -f "$p/src/main.py" ] || bad "state: .devenv gone, code kept"

p=$(mkproj c)
expect 0 "remove: folder" -- rm_cli --tier folder --confirm "$p" --ident "$(ident_of "$p")" --root "$R/root" "$p"
[ ! -e "$p" ] && [ -d "$R/root" ] || bad "folder: the project gone, the root kept"

p=$(mkproj d)
expect 0 "remove: without devenv, nothing can be running" -- "$cli" remove --tier files --confirm "$p" --ident "$(ident_of "$p")" --root "$R/root" "$p"
[ ! -e "$p/devenv.nix" ] || bad "remove without devenv"

echo "cli: $pass passed, $fail failed"
[ "$fail" = 0 ]
