# nixarchy-devenv: the half of the plugin that touches the disk.
#
# The QML plugin draws this command's JSON and calls it by argv; it never
# reads a project directory or runs devenv itself, except to open a terminal.
# That keeps every check that protects your files in one place that can be
# tested from a shell, and makes the plugin's features usable without it.
#
# pkgs/cli.nix prepends `share=<store path>` to this file. `devenv`, `git` and
# `nix` are NOT runtime inputs: devenv bundles its own Nix, and a machine that
# never asked for devenv must not get that closure through this command.
#
# Exit codes: 0 ok, 1 usage, 2 refused, 3 missing dependency, 4 the command
# this ran failed. JSON goes to stdout as one document; messages to stderr.

index="$share/templates.json"
personal_dir="${XDG_CONFIG_HOME:-$HOME/.config}/nixarchy-devenv/templates"

die() {
  local code=$1
  shift
  printf 'nixarchy-devenv: %s\n' "$@" >&2
  exit "$code"
}

need() {
  command -v "$1" >/dev/null 2>&1 && return 0
  case "$1" in
    devenv)
      die 3 "devenv is not installed." \
        "On nixarchy: nixarchy-service-enable devenv && nixarchy apply" \
        "Elsewhere: https://devenv.sh/getting-started/"
      ;;
    *) die 3 "$1 is not installed, and this needs it." ;;
  esac
}

# ---- templates ----------------------------------------------------------------

# Personal templates: ~/.config/nixarchy-devenv/templates/<id>/ with a
# template.json and a devenv.nix. Read, never evaluated. A bad one is skipped
# with a warning rather than hiding the rest.
personal_json() {
  local d id warn=${1:-quiet}
  [ -d "$personal_dir" ] || { echo '[]'; return; }
  for d in "$personal_dir"/*/; do
    [ -d "$d" ] || continue
    id=$(basename "$d")
    if ! [[ $id =~ ^[a-z0-9-]+$ ]]; then
      [ "$warn" = quiet ] || echo "nixarchy-devenv: skipped personal template '$id': ids are [a-z0-9-]" >&2
      continue
    fi
    if [ ! -f "$d/devenv.nix" ] || [ ! -f "$d/template.json" ]; then
      [ "$warn" = quiet ] || echo "nixarchy-devenv: skipped personal template '$id': needs template.json and devenv.nix" >&2
      continue
    fi
    if jq -e --arg id "$id" 'any(.[]; .id == $id)' "$index" >/dev/null; then
      [ "$warn" = quiet ] || echo "nixarchy-devenv: skipped personal template '$id': a built-in template has that id" >&2
      continue
    fi
    # Tested here rather than left to jq's exit status, in the same shape as
    # the three checks above. `select(.version == 1)` inside the filter below
    # produces no output on a non-match and still exits 0, so a valid
    # template.json with the wrong version used to be dropped in silence while
    # its two neighbouring mistakes explained themselves.
    if ! jq -e '.version == 1' "$d/template.json" >/dev/null 2>&1; then
      [ "$warn" = quiet ] || echo "nixarchy-devenv: skipped personal template '$id': template.json is not version 1 JSON" >&2
      continue
    fi
    jq -c --arg id "$id" '
      {id: $id, kind: "personal", group: "Yours",
       label: (.label // $id | tostring), note: (.note // "" | tostring)}
    ' "$d/template.json"
  done | jq -s '.'
}

all_templates() {
  jq -s '.[0] + .[1]' "$index" <(personal_json "${1:-quiet}")
}

template_field() {
  all_templates | jq -r --arg id "$1" --arg f "$2" \
    'map(select(.id == $id))[0] | if . != null and has($f) then .[$f] | if type == "array" then join(" ") else tostring end else empty end'
}

cmd_templates() {
  [ "${1:-}" = "--json" ] || die 1 "usage: nixarchy-devenv templates --json"
  all_templates warn
}

cmd_help() {
  echo "Templates:"
  all_templates warn | jq -r '.[] | [.id, .label + (if .yaml then " (devenv.yaml)" else "" end), .group] | @tsv' |
    while IFS=$'\t' read -r id label group; do
      printf '  %-12s %-34s %s\n' "$id" "$label" "[$group]"
    done
  cat <<'EOF'

  nixarchy-devenv init [--allow] [--no-git] <template> [provider...]
      scaffold the current directory
  nixarchy-devenv new [--allow] [--no-git] [--agents] [--make-parent] --parent DIR --name NAME <template> [provider...]
      create DIR/NAME and scaffold it; --agents adds AGENTS.md, CLAUDE.md,
      .mcp.json and a devenv skill, for the templates that have them;
      --make-parent creates DIR when it is missing
  nixarchy-devenv list --json [--root DIR]...
  nixarchy-devenv templates --json
  nixarchy-devenv status --json DIR
  nixarchy-devenv remove --tier files|state|folder --confirm DIR --ident DEV:INO --root DIR [--root DIR]... DIR

--allow runs `devenv allow` afterwards, so the environment activates on cd.
It is off unless you ask: a devenv.nix is code that runs when you enter it.
EOF
}

# ---- init / new ---------------------------------------------------------------

# Upstream's scaffold has one commented language line -- `# languages.rust.enable
# = true;` at 2.3.1 -- which is where a reader looks, so the preset replaces it.
# Matched on shape, not on `rust`. If upstream drops the comment the preset goes
# before the last column-zero `}` instead, never nowhere.
splice_preset() {
  local file=$1 placeholder close
  placeholder='^[[:space:]]*# languages\.[a-z0-9]+\.enable = true;[[:space:]]*$'
  if grep -qE "$placeholder" devenv.nix; then
    sed -i -E "/$placeholder/{
      r $file
      d
    }" devenv.nix
    return 0
  fi
  # No placeholder and no closing brace at column zero: there is nowhere the
  # preset could land inside the top-level attrset. Appending at the end of
  # the file would put the option lines outside it and produce a devenv.nix
  # that may not evaluate, so refuse and let the caller say so.
  close=$(grep -n '^}' devenv.nix | tail -1 | cut -d: -f1) || true
  [ -n "$close" ] || return 1
  sed -i "$((close - 1))r $file" devenv.nix
}

splice_shell_packages() {
  local file=$1 packages
  [ -f "$file" ] || return 0
  packages=$(cat "$file")
  [ -n "$packages" ] || return 0
  grep -q '^  packages = \[ pkgs.git \];$' devenv.nix || return 1
  sed -i "s|^  packages = \[ pkgs.git \];$|  packages = [ pkgs.git ] ++ [ $packages ];|" devenv.nix
}

splice_secret_scaffold() {
  local file=$1 close
  close=$(grep -n '^}' devenv.nix | tail -1 | cut -d: -f1) || true
  [ -n "$close" ] || return 1
  sed -i "$((close - 1))r $file" devenv.nix
}

install_secret_scaffold() {
  splice_secret_scaffold "$share/secret-scaffold.nix" ||
    die 4 "devenv init wrote a devenv.nix without a closing '}', so the secret scaffold was not added."
  cp "$share/secrets.nix" secrets.nix
  mkdir -p secrets
  : >secrets/.gitkeep
}

# Set by cmd_new only: which data/agents text to write, if any.
agent_stack=""

cmd_init() {
  local allow=0 git=1
  while [ $# -gt 0 ]; do
    case "$1" in
      --allow) allow=1 ;;
      --no-git) git=0 ;;
      --agents) die 1 "--agents only works with 'new', which starts from an empty directory." ;;
      -*) die 1 "unknown option $1" ;;
      *) break ;;
    esac
    shift
  done
  [ $# -ge 1 ] || die 1 "usage: nixarchy-devenv init [--allow] [--no-git] <template> [provider...]"
  local tpl=$1
  shift
  local kind
  kind=$(template_field "$tpl" kind)
  [ -n "$kind" ] || { cmd_help >&2; die 1 "no template '$tpl'."; }

  # A refusal, not a merge: against a devenv.nix somebody has been working in
  # there is no scaffold to splice into and no honest guess where lines go.
  if [ -e devenv.nix ]; then
    if [ "$kind" = preset ]; then
      {
        echo "nixarchy-devenv: this directory already has a devenv.nix."
        echo "To add the '$tpl' lines by hand:"
        echo
        sed 's/^/  /' "$share/presets/$tpl.nix"
        if [ -f "$share/presets/$tpl.yaml" ]; then
          echo
          echo "and to devenv.yaml:"
          echo
          sed 's/^/  /' "$share/presets/$tpl.yaml"
        fi
      } >&2
      exit 2
    fi
    die 2 "this directory already has a devenv.nix."
  fi

  if [ "$kind" != generator ] && [ $# -gt 0 ]; then
    die 1 "'$tpl' takes no providers."
  fi

  case "$kind" in
    preset)
      need devenv
      devenv init || die 4 "devenv init failed."
      if ! splice_shell_packages "$share/preset-packages/$tpl"; then
        die 4 "devenv init wrote a packages line nixarchy-devenv does not recognise; add the template's tools by hand."
      fi
      if ! splice_preset "$share/presets/$tpl.nix"; then
        {
          echo "nixarchy-devenv: devenv init wrote a devenv.nix nixarchy-devenv does not recognise (no closing '}' at column zero)."
          echo "Add the '$tpl' lines by hand:"
          echo
          sed 's/^/  /' "$share/presets/$tpl.nix"
        } >&2
        exit 4
      fi
      # Appended, never merged by rewriting: devenv's scaffold stays as it
      # wrote it. A second top-level key would be a YAML error, so an init
      # that already wrote one is a refusal with the keys to add by hand.
      if [ -f "$share/presets/$tpl.yaml" ]; then
        if grep -q '^nixpkgs:' devenv.yaml 2>/dev/null; then
          {
            echo "nixarchy-devenv: devenv.yaml already has a nixpkgs: key. Add these under it by hand:"
            echo
            sed 's/^/  /' "$share/presets/$tpl.yaml"
          } >&2
          exit 4
        fi
        { echo; cat "$share/presets/$tpl.yaml"; } >>devenv.yaml
      fi
      if [ "$(template_field "$tpl" secretPolicy)" = agenix ]; then
        install_secret_scaffold
      fi
      ;;
    scaffold)
      "$share/scaffold.sh" "$tpl" "$share" || die 4 "the '$tpl' scaffold failed."
      ;;
    personal)
      # -n: never overwrite. Checked above that devenv.nix is absent; a
      # devenv.yaml already here is kept and said so.
      cp -n --no-preserve=mode "$personal_dir/$tpl/devenv.nix" devenv.nix
      if [ -f "$personal_dir/$tpl/devenv.yaml" ]; then
        if [ -e devenv.yaml ]; then
          echo "nixarchy-devenv: kept the existing devenv.yaml" >&2
        else
          cp -n --no-preserve=mode "$personal_dir/$tpl/devenv.yaml" devenv.yaml
        fi
      fi
      ;;
    generator)
      [ $# -ge 1 ] || die 1 "'$tpl' needs at least one provider: $(template_field "$tpl" providers)"
      local p allowed
      allowed=" $(template_field "$tpl" providers) "
      for p in "$@"; do
        [[ $allowed == *" $p "* ]] || die 1 "'$p' is not a provider of '$tpl'. Providers:$allowed"
      done
      if [ "$git" = 0 ] && [ "$(template_field "$tpl" honours_git)" = false ]; then
        die 1 "'$tpl' always runs git init, so --no-git cannot be honoured."
      fi
      # Mirrors the line above: a generator that declares it does not honour
      # the allow toggle must not be handed --allow. The catalogue's
      # declaration is the consent boundary, so this refuses rather than
      # silently dropping the flag.
      if [ "$allow" = 1 ] && [ "$(template_field "$tpl" honours_allow)" = false ]; then
        die 1 "'$tpl' never allows automatic activation, so --allow cannot be honoured."
      fi
      need nix
      nix --extra-experimental-features 'nix-command flakes' run "$(template_field "$tpl" flake)/$(template_field "$tpl" rev)" -- "$@" ||
        die 4 "the '$tpl' generator failed."
      ;;
  esac

  if [ "$git" = 1 ] && ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    need git
    git init -q || die 4 "git init failed."
  fi

  echo "$tpl" >.devenv-template

  if [ -n "$agent_stack" ]; then write_agents "$agent_stack"; fi

  # Last: nothing that can fail comes after it, so a failed create never leaves
  # its path in devenv's allow list.
  if [ "$allow" = 1 ]; then
    need devenv
    devenv allow || die 4 "devenv allow failed."
  fi

  cat <<EOF

Scaffolded a $tpl project in $PWD.

The first \`devenv shell\` here fetches the inputs devenv.yaml names -- it needs
the network once, takes a while, and writes devenv.lock. Commit the lock with
devenv.nix and devenv.yaml: it is what makes this reproducible.
EOF
  if [ "$allow" = 0 ]; then
    echo
    echo "Not allowed for automatic activation. Run \`devenv shell\`, or \`devenv allow\`"
    echo "here to have it activate when you cd in."
  fi
}

# Only ever run in the directory cmd_new has just made. No-clobber, so a file
# devenv init wrote is a refusal and not a loss. set -e is off here (cmd_new
# calls this on the left of ||), hence a die on every write.
write_new() {
  local dest=$1
  shift
  (set -C && cat "$@" >"$dest") || die 4 "could not write $dest: devenv init may already have written one."
}
write_agents() {
  write_new AGENTS.md "$share/agents/common.md" "$share/agents/$1.md"
  write_new CLAUDE.md <(echo "@AGENTS.md")
  write_new .mcp.json "$share/agents/mcp.json"
  # One at a time: a single mkdir carries on past a failed parent, and would
  # then follow a .claude that is a symlink.
  local d
  for d in .claude .claude/skills .claude/skills/devenv; do
    mkdir "$d" || die 4 "could not create $d."
  done
  write_new .claude/skills/devenv/SKILL.md "$share/agents/skill.md"
}

cmd_new() {
  local flags=() parent="" name="" agents=0 make_parent=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --allow | --no-git) flags+=("$1") ;;
      --agents) agents=1 ;;
      --make-parent) make_parent=1 ;;
      --parent) parent=${2:-}; shift ;;
      --name) name=${2:-}; shift ;;
      -*) die 1 "unknown option $1" ;;
      *) break ;;
    esac
    shift
  done
  [ -n "$parent" ] && [ -n "$name" ] && [ $# -ge 1 ] ||
    die 1 "usage: nixarchy-devenv new [--allow] [--no-git] [--agents] [--make-parent] --parent DIR --name NAME <template> [provider...]"
  [[ $name =~ ^[A-Za-z0-9_][A-Za-z0-9._-]*$ ]] ||
    die 1 "project names are letters, digits, '.', '_' and '-', starting with a letter, digit or '_'."
  parent=$(expand_root "$parent")
  [[ $parent == /* ]] || die 1 "the parent directory must be an absolute path or start with ~."
  [ -d "$parent" ] || [ "$make_parent" = 1 ] || die 2 "$parent does not exist."
  local dir="$parent/$name"
  [ ! -e "$dir" ] && [ ! -L "$dir" ] || die 2 "$dir already exists. Pick another name, or run init inside it."
  [ -n "$(template_field "$1" kind)" ] || { cmd_help >&2; die 1 "no template '$1'."; }
  if [ "$agents" = 1 ]; then
    agent_stack=$(template_field "$1" agents)
    [ -n "$agent_stack" ] || die 1 "'$1' has no agent files, so --agents cannot be honoured."
  fi

  # The topmost directory this creates, so a failed create takes that away too.
  local made="" up=$parent
  if [ "$make_parent" = 1 ]; then
    while [ ! -e "$up" ] && [ ! -L "$up" ]; do made=$up; up=$(dirname "$up"); done
    mkdir -p "$parent" || die 4 "could not create $parent."
  fi
  mkdir "$dir" || die 4 "could not create $dir."
  # The directory is ours until init succeeds, so a failed create takes it
  # away again rather than leaving a half-project that blocks the retry.
  local rc=0
  (cd "$dir" && cmd_init "${flags[@]}" "$@") || rc=$?
  if [ "$rc" != 0 ]; then
    rm -rf -- "$dir"
    # Only directories that are still empty: nothing in them is ours to delete.
    [ -z "$made" ] || find "$made" -depth -type d -empty -delete
    die "$rc" "creating $dir failed; removed the partial directory."
  fi
}

# ---- list ---------------------------------------------------------------------

expand_root() {
  case "$1" in
    \~) echo "$HOME" ;;
    \~/*) echo "$HOME/${1:2}" ;;
    *) echo "$1" ;;
  esac
}

# The template a project was made from, if we made it. Anything else is
# "custom": guessing from the contents of devenv.nix would be a guess.
template_of() {
  local t=""
  [ -f "$1/.devenv-template" ] && t=$(head -n1 "$1/.devenv-template")
  if [[ $t =~ ^[a-z0-9-]+$ ]]; then echo "$t"; else echo custom; fi
}

# True when DIR or any ancestor has a devenv.nix; -e, as devenv's .exists().
shadowed() {
  local d=$1
  while :; do
    [ -e "$d/devenv.nix" ] && return 0
    [ "$d" = / ] && return 1
    d=$(dirname -- "$d")
  done
}

cmd_list() {
  [ "${1:-}" = "--json" ] || die 1 "usage: nixarchy-devenv list --json [--root DIR]..."
  shift
  local roots=() r
  while [ $# -gt 0 ]; do
    case "$1" in
      --root) [ -n "${2:-}" ] || die 1 "--root needs a directory"; roots+=("$(expand_root "$2")"); shift ;;
      *) die 1 "unknown argument $1" ;;
    esac
    shift
  done

  local tmp
  tmp=$(mktemp -d)
  # shellcheck disable=SC2064
  trap "rm -rf '$tmp'" EXIT
  : >"$tmp/candidates"
  : >"$tmp/warnings"
  : >"$tmp/allowed"

  # Roots: -H follows a symlink only when it IS the root (~/Source is often
  # one) and never below it. The pruned directories are where vendored copies
  # of other people's devenv.nix live. Each root is also reported
  # canonically: rows are canonical paths, and "is this a root" has to compare
  # like with like.
  : >"$tmp/roots"
  for r in "${roots[@]}"; do
    if [ ! -d "$r" ] || [ ! -r "$r" ] || [ ! -x "$r" ]; then
      echo "$r is missing or unreadable" >>"$tmp/warnings"
      continue
    fi
    printf '%s\t%s\n' "$r" "$(realpath -e -- "$r")" >>"$tmp/roots"
    find -H "$r" -maxdepth 3 \
      \( -name .git -o -name node_modules -o -name .devenv -o -name .direnv \) -prune \
      -o -name devenv.nix -type f -printf '%h\0' 2>/dev/null >>"$tmp/candidates"
  done

  # The allow list: a hint, read and never written. A line that is not JSON
  # with a string path is counted rather than fatal -- devenv may be halfway
  # through writing it.
  local af skipped=0 total=0 good=0
  af=${DEVENV_HOME:+$DEVENV_HOME/allowed}
  af=${af:-${XDG_DATA_HOME:-$HOME/.local/share}/devenv/allowed}
  if [ -f "$af" ]; then
    total=$(grep -c . "$af" || true)
    jq -R -r 'fromjson? | .path? | select(type == "string" and startswith("/"))' "$af" \
      >"$tmp/allowed.raw" 2>/dev/null || true
    good=$(grep -c . "$tmp/allowed.raw" || true)
    skipped=$((total - good))
    while IFS= read -r r; do
      if [ -f "$r/devenv.nix" ] && [ ! -L "$r/devenv.nix" ]; then
        printf '%s\0' "$r" >>"$tmp/candidates"
      fi
      realpath -e -- "$r" 2>/dev/null >>"$tmp/allowed" || true
    done <"$tmp/allowed.raw"
  fi

  # Deduped by realpath; the path shown is that realpath, which is what a
  # removal later has to match exactly.
  local d real
  declare -A seen=()
  while IFS= read -r -d '' d; do
    real=$(realpath -e -- "$d" 2>/dev/null) || continue
    [ -z "${seen[$real]:-}" ] || continue
    seen[$real]=1
    jq -n -c \
      --arg path "$real" \
      --arg name "$(basename "$real")" \
      --argjson allowed "$(grep -qxF -- "$real" "$tmp/allowed" && echo true || echo false)" \
      --argjson lockfile "$([ -f "$real/devenv.lock" ] && echo true || echo false)" \
      --arg template "$(template_of "$real")" \
      --argjson hasProcesses "$(grep -qE '^[[:space:]]*(processes|services)[[:space:]]*[.=]' "$real/devenv.nix" && echo true || echo false)" \
      --arg ident "$(stat -c '%d:%i' -- "$real")" \
      --argjson mtime "$(stat -c %Y "$real/devenv.nix")" \
      '$ARGS.named + {from: "", profiles: []}'
  done <"$tmp/candidates" >"$tmp/rows"

  # Bound environments: `devenv --from SRC allow` writes the allow line as
  # {"path", "from", "profiles"} and nothing else records the binding
  # (TrustEntry in devenv/src/commands/hook.rs, read at v2.3.1). devenv only
  # consults a binding when no devenv.nix exists in the directory or any
  # ancestor (find_project_root, then trusted_from), so neither do we. Its
  # source is shown as text, never fetched; Start is offered because what the
  # source defines cannot be known without evaluating it.
  if [ -f "$af" ]; then
    jq -R -c 'fromjson? | select((.path | type) == "string" and (.path | startswith("/")) and (.from | type) == "string")
      | {path, from, profiles: ((.profiles // []) | if type == "array" then map(strings) else [] end)}' \
      "$af" 2>/dev/null >"$tmp/bound" || true
    local b
    while IFS= read -r b; do
      real=$(realpath -e -- "$(jq -r .path <<<"$b")" 2>/dev/null) || continue
      [ -d "$real" ] && [ -z "${seen[$real]:-}" ] || continue
      shadowed "$real" && continue
      seen[$real]=1
      jq -c \
        --arg path "$real" \
        --arg name "$(basename "$real")" \
        --argjson lockfile "$([ -f "$real/devenv.lock" ] && echo true || echo false)" \
        --arg ident "$(stat -c '%d:%i' -- "$real")" \
        --argjson mtime "$(stat -c %Y "$real")" \
        '{path: $path, name: $name, allowed: true, lockfile: $lockfile, template: "custom",
          hasProcesses: true, ident: $ident, mtime: $mtime, from, profiles}' <<<"$b"
    done <"$tmp/bound" >>"$tmp/rows"
  fi

  jq -n \
    --slurpfile rows "$tmp/rows" \
    --rawfile warnings "$tmp/warnings" \
    --rawfile roots "$tmp/roots" \
    --argjson skipped "$skipped" \
    '($roots | split("\n") | map(select(. != "") | split("\t") | {given: .[0], canonical: .[1]})) as $map
     | {rows: $rows, roots: ($map | map(.canonical) | unique), rootMap: $map,
      warnings: ($warnings | split("\n") | map(select(. != ""))), skipped: $skipped}'
}

# ---- status -------------------------------------------------------------------

# Read-only, and fast: with no process manager running, devenv answers in
# ~0.1 s without evaluating anything (measured at 2.3.1). Anything that is not
# one of its two known answers is "unknown" -- and unknown blocks removal.
cmd_status() {
  [ "${1:-}" = "--json" ] && [ -n "${2:-}" ] || die 1 "usage: nixarchy-devenv status --json DIR"
  local dir=$2 out rc=0
  [ -d "$dir" ] || die 2 "$dir is not a directory."
  if ! command -v devenv >/dev/null 2>&1; then
    jq -n '{state: "unknown", devenv: false, processes: []}'
    return
  fi
  out=$(cd "$dir" && timeout "${NIXARCHY_DEVENV_STATUS_TIMEOUT:-10}" devenv processes list 2>&1) || rc=$?
  # A process row is `name   status restarts: N`, then ` ports: http:8080, …` if
  # the process listens anywhere (#75). Anything else in the output
  # is devenv's progress on stderr ("• Validating lock", "✓ …"), which is not
  # a process and must not become one.
  local rows
  # The count has to be a number, and only ports may follow it: a stray line that
  # merely contains the word would otherwise become a process, and the row
  # would read "running" where the rule says anything unrecognised is unknown.
  rows=$(printf '%s\n' "$out" | grep -E '^[^[:space:]]+[[:space:]]+[^[:space:]]+[[:space:]]+restarts:[[:space:]]*[0-9]+([[:space:]]+ports:[[:space:]]+[^[:space:],]+:[0-9]+(,[[:space:]]+[^[:space:],]+:[0-9]+)*)?[[:space:]]*$' || true)
  if [ "$rc" = 0 ] && [ -n "$rows" ]; then
    printf '%s\n' "$rows" | jq -R -s '
      {state: "running", devenv: true,
       processes: (split("\n") | map(select(test("\\S")) | capture("^(?<name>\\S+)\\s+(?<status>\\S+)")?) )}'
  elif [ "$rc" != 124 ] && printf '%s' "$out" | grep -q 'No process manager is running'; then
    jq -n '{state: "stopped", devenv: true, processes: []}'
  else
    jq -n --arg why "$(printf '%s' "$out" | tail -n 3)" '{state: "unknown", devenv: true, processes: [], detail: $why}'
  fi
}

# ---- remove -------------------------------------------------------------------

# The one command here that deletes. Every check runs HERE, immediately before
# anything is removed -- the plugin checks too, but the plugin is a UI and this
# is the thing holding the knife. Any doubt is a refusal (exit 2) and nothing
# is touched.
#
#   files   devenv.nix, devenv.yaml, devenv.lock, .devenv-template, and .devenv/
#           EXCEPT .devenv/state (a service's data -- a database -- lives there),
#           then `devenv revoke`. Your code stays.
#   state   the above, and .devenv/state.
#   folder  the whole directory.
#
# .envrc is never removed: this tool never writes one, so no .envrc can be
# byte-identical to ours, and one somebody wrote is theirs.
# Everything that must be true of the target. Pure reads, microseconds. Called
# once up front so a bad request is refused before any subprocess runs, and
# again as the last statement before anything is deleted -- that second call is
# the authoritative one. Dynamically scoped: it reads cmd_remove's locals.
# A refusal from the second verify_target call comes after `devenv revoke` has
# already run, so it has to say so: the directory is still there, but it is no
# longer allowed.
refuse() {
  [ "${revoked:-0}" = 1 ] &&
    echo "nixarchy-devenv: $dir was revoked before this refusal; run \`devenv allow\` there if you still want automatic activation." >&2
  die 2 "$1"
}

verify_target() {
  [ "$confirm" = "$dir" ] || refuse "refused: --confirm does not name $dir exactly."
  local canon
  canon=$(realpath -e -- "$dir" 2>/dev/null) || refuse "refused: $dir does not exist."
  [ "$canon" = "$dir" ] || refuse "refused: $dir is not a canonical path (it resolves to $canon)."
  [ "$dir" != / ] || refuse "refused: /."
  local home
  home=$(realpath -e -- "$HOME" 2>/dev/null || echo "$HOME")
  [ "$dir" != "$home" ] || refuse "refused: your home directory."
  case "$home/" in "$dir"/*) refuse "refused: $dir contains your home directory." ;; esac
  local r rc
  for r in "${roots[@]}"; do
    rc=$(realpath -e -- "$(expand_root "$r")" 2>/dev/null) ||
      refuse "refused: the project root $r cannot be resolved; it may be on a drive that is not mounted. Removal needs every root to resolve."
    case "$rc/" in "$dir"/*) refuse "refused: $dir is a project root, or contains one ($rc)." ;; esac
  done
  [ -f "$dir/devenv.nix" ] && [ ! -L "$dir/devenv.nix" ] || refuse "refused: $dir has no devenv.nix of its own."
  [ "$(stat -c '%d:%i' -- "$dir")" = "$ident" ] ||
    refuse "refused: $dir is not the directory that was listed; it has been replaced since. Refresh and try again."
}

cmd_remove() {
  local tier="" confirm="" ident="" dir="" roots=() revoked=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --tier) tier=${2:-}; shift ;;
      --confirm) confirm=${2:-}; shift ;;
      --ident) ident=${2:-}; shift ;;
      # A plugin older than this command. Say so rather than "unknown option".
      --dev) die 1 "--dev is gone; the plugin calling this is older than the command. Update the plugin." ;;
      --root) [ -n "${2:-}" ] || die 1 "--root needs a directory"; roots+=("$2"); shift ;;
      -*) die 1 "unknown option $1" ;;
      *) [ -z "$dir" ] || die 1 "one directory at a time"; dir=$1 ;;
    esac
    shift
  done
  case "$tier" in files | state | folder) ;; *) die 1 "--tier is files, state or folder" ;; esac
  [ -z "$ident" ] || [[ $ident =~ ^[0-9]+:[0-9]+$ ]] ||
    die 1 "--ident is DEV:INO, as \`list --json\` reports it."
  [ -n "$dir" ] && [ -n "$confirm" ] && [ -n "$ident" ] ||
    die 1 "usage: nixarchy-devenv remove --tier files|state|folder --confirm DIR --ident DEV:INO --root DIR [--root DIR]... DIR"
  [ ${#roots[@]} -gt 0 ] ||
    die 1 "remove needs at least one --root: with none there is nothing to protect the project roots."

  verify_target

  # Processes: stopped, or no devenv at all. Unknown is a no -- a database
  # losing its files under a running server is the failure this prevents.
  local status_json state
  status_json=$(cmd_status --json "$dir")
  state=$(printf '%s' "$status_json" | jq -r '.state + " " + (.devenv | tostring)')
  case "$state" in
    "stopped true" | *" false") ;;
    "running true") die 2 "refused: processes are running in $dir; stop them first." ;;
    *)
      # A refused connection is not a running process: it is a manager that
      # died without cleaning up, leaving its socket behind. devenv then
      # cannot answer, so neither can we, and the refusal stands -- but on its
      # own it is a dead end, since there is nothing running to stop. Say what
      # clears it. Verified against devenv 2.3.1: `up -d` re-establishes the
      # manager over the stale socket, and `processes down` then leaves it
      # reporting stopped.
      case "$(printf '%s' "$status_json" | jq -r '.detail // ""')" in
        *"Connection refused"* | *"Failed to connect"*)
          echo "nixarchy-devenv: devenv's process manager is gone but its socket is still there, so it cannot say what is running." >&2
          echo "nixarchy-devenv: run 'devenv up -d' then 'devenv processes down' in $dir to clear it, then try again." >&2
          ;;
      esac
      die 2 "refused: could not tell whether processes are running in $dir."
      ;;
  esac

  if command -v devenv >/dev/null 2>&1; then
    (cd "$dir" && devenv revoke) >/dev/null 2>&1 || echo "nixarchy-devenv: devenv revoke failed; continuing" >&2
    revoked=1
  fi

  # The authoritative check. Everything above it -- a devenv processes list
  # under a ten-second timeout, then a devenv revoke -- is subprocess time in
  # which the directory could have been renamed away and another moved into
  # its place. These are pure reads costing microseconds, so they run again
  # here. Nothing may be inserted between this line and the delete below; the
  # residue is the microsecond between them, which only holding an open fd on
  # the directory could close.
  verify_target

  if [ "$tier" = folder ]; then
    rm -rf -- "$dir" || die 4 "could not remove $dir."
    echo "Removed $dir."
    return
  fi

  rm -f -- "$dir/devenv.nix" "$dir/devenv.yaml" "$dir/devenv.lock" "$dir/.devenv-template"
  if [ -L "$dir/.devenv" ]; then
    rm -f -- "$dir/.devenv"
  elif [ -d "$dir/.devenv" ]; then
    if [ "$tier" = state ]; then
      rm -rf -- "$dir/.devenv"
    else
      find "$dir/.devenv" -mindepth 1 -maxdepth 1 ! -name state -exec rm -rf -- {} +
      rmdir -- "$dir/.devenv" 2>/dev/null || true
    fi
  fi
  if [ "$tier" = state ]; then
    echo "Removed devenv's files and state from $dir. Your code is still there."
  else
    echo "Removed devenv's files from $dir, keeping .devenv/state. Your code is still there."
  fi
}

# ---- dispatch -----------------------------------------------------------------

case "${1:-help}" in
  templates) shift; cmd_templates "$@" ;;
  init) shift; cmd_init "$@" ;;
  new) shift; cmd_new "$@" ;;
  list) shift; cmd_list "$@" ;;
  status) shift; cmd_status "$@" ;;
  remove) shift; cmd_remove "$@" ;;
  help | -h | --help) cmd_help ;;
  *) cmd_help >&2; die 1 "unknown command '$1'." ;;
esac
