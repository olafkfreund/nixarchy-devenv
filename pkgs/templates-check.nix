# `nix run .#templates-check [id...]` -- scaffold every template with the real
# CLI and a real devenv, and evaluate it. Needs the network, so it is not in
# `nix flake check`; run it before changing data/templates.nix and before a
# release.
#
# Hermetic about the one thing that matters: devenv's trust data. The runner
# this replaces (nixarchy's devenv-presets) moved HOME but inherited
# XDG_DATA_HOME, and every run added its temp directories to the invoking
# user's real allow list -- 80 dead entries on p620. Here every scaffold runs
# under `env -i` with HOME, XDG_* and DEVENV_HOME all inside one temp root, and
# the real allow list's checksum is compared before and after.
{
  writeShellApplication,
  cli,
  devenv,
  cacert,
  coreutils,
  git,
  jq,
}:
writeShellApplication {
  name = "templates-check";
  runtimeInputs = [
    cli
    devenv
    coreutils
    git
    jq
  ];
  text = ''
    real_allowed=''${DEVENV_HOME:+$DEVENV_HOME/allowed}
    real_allowed=''${real_allowed:-''${XDG_DATA_HOME:-$HOME/.local/share}/devenv/allowed}
    sum() { if [ -f "$real_allowed" ]; then sha256sum <"$real_allowed"; else echo absent; fi; }
    before=$(sum)

    root=$(mktemp -d)
    cleanup() { chmod -R u+w "$root" 2>/dev/null; rm -rf "$root"; }
    trap cleanup EXIT
    mkdir -p "$root/home" "$root/p"

    # PATH, the Nix variables and the CA bundle pass through (devenv and the
    # cloud generator fetch from GitHub through the daemon); nothing else from
    # the invoking session does. Without a CA bundle devenv's fetch fails as
    # "the SSL certificate is invalid", so fall back to nixpkgs' own.
    ca=''${SSL_CERT_FILE:-''${NIX_SSL_CERT_FILE:-${cacert}/etc/ssl/certs/ca-bundle.crt}}
    iso() {
      env -i PATH="$PATH" TERM=dumb \
        NIX_PATH="''${NIX_PATH:-}" NIX_REMOTE="''${NIX_REMOTE:-}" \
        SSL_CERT_FILE="$ca" NIX_SSL_CERT_FILE="$ca" \
        HOME="$root/home" XDG_CONFIG_HOME="$root/home/.config" XDG_DATA_HOME="$root/home/.local/share" \
        XDG_STATE_HOME="$root/home/.local/state" XDG_CACHE_HOME="$root/home/.cache" \
        "$@"
    }

    index=$(iso nixarchy-devenv templates --json)
    if [ $# -gt 0 ]; then
      ids=("$@")
    else
      mapfile -t ids < <(jq -r '.[].id' <<<"$index")
    fi

    failed=()
    for id in "''${ids[@]}"; do
      kind=$(jq -r --arg id "$id" '.[] | select(.id == $id) | .kind' <<<"$index")
      args=(--no-git)
      extra=()
      if [ "$kind" = generator ]; then
        args=()
        extra=("$(jq -r --arg id "$id" '.[] | select(.id == $id) | .providers[0]' <<<"$index")")
      fi
      agents=$(jq -r --arg id "$id" '.[] | select(.id == $id) | .agents // empty' <<<"$index")
      if [ -n "$agents" ]; then args+=(--agents); fi
      printf '%-12s ' "$id"
      if ! iso nixarchy-devenv new "''${args[@]}" --parent "$root/p" --name "$id" "$id" "''${extra[@]}" >"$root/$id.log" 2>&1; then
        echo "FAIL (scaffold)"; sed 's/^/    /' "$root/$id.log" | tail -20; failed+=("$id"); continue
      fi
      policy=$(jq -r --arg id "$id" '.[] | select(.id == $id) | .secretPolicy' <<<"$index")
      project="$root/p/$id"
      case "$policy" in
        agenix|external-agenix)
          [ -f "$project/secrets.nix" ] && [ -d "$project/secrets" ] || {
            echo "FAIL (secret files)"; echo "    $policy project has no secrets.nix/secrets/"; failed+=("$id"); continue;
          }
          for secret_file in "$project"/secrets/*; do
            [ -e "$secret_file" ] || continue
            case "$(basename "$secret_file")" in
              .gitkeep|*.age) ;;
              *) echo "FAIL (plaintext secret file)"; echo "    $secret_file"; failed+=("$id"); continue 2 ;;
            esac
          done
          if [ "$policy" = agenix ] && ! grep -q 'secret-add' "$project/devenv.nix"; then
            echo "FAIL (secret helpers)"; echo "    agenix preset has no secret-add helper"; failed+=("$id"); continue
          fi
          if [ "$policy" = external-agenix ] && ! grep -R -q 'secret-user-add' "$project"; then
            echo "FAIL (secret helpers)"; echo "    generator has no recipient helper"; failed+=("$id"); continue
          fi
          ;;
        *)
          echo "FAIL (secret policy)"; echo "    unsupported policy '$policy'"; failed+=("$id"); continue
          ;;
      esac
      case "$id" in
        local-ai) expected_packages='pkgs.ollama pkgs.llama-cpp pkgs.nvtopPackages.full pkgs.pciutils pkgs.clinfo' ;;
        ai-providers) expected_packages='pkgs.curl pkgs.jq' ;;
        *) expected_packages="" ;;
      esac
      declared_packages=$(jq -r --arg id "$id" '.[] | select(.id == $id) | (.shellPackages // []) | join(" ")' <<<"$index")
      if [ "$declared_packages" != "$expected_packages" ]; then
        echo "FAIL (shell packages)"; echo "    $id declares '$declared_packages', expected '$expected_packages'"; failed+=("$id"); continue
      fi
      if [ -n "$expected_packages" ] && ! grep -Fq "packages = [ pkgs.git ] ++ [ $expected_packages ];" "$project/devenv.nix"; then
        echo "FAIL (shell packages)"; echo "    generated package list is missing from $project/devenv.nix"; failed+=("$id"); continue
      fi
      # `devenv info` is the cheapest command that evaluates the whole module.
      if ! (cd "$project" && iso devenv info) >>"$root/$id.log" 2>&1; then
        echo "FAIL (devenv info)"; tail -20 "$root/$id.log" | sed 's/^/    /'
        sed 's/^/    | /' "$root/p/$id/devenv.nix"; failed+=("$id"); continue
      fi
      if [ "$kind" = scaffold ]; then
        case "$id" in
          omarchy-plugin)
            [ -f "$project/manifest.json" ] && [ -f "$project/BarWidget.qml" ] &&
              [ -f "$project/Model.js" ] && [ -x "$project/scripts/validate" ] || {
                echo "FAIL (scaffold files)"; echo "    omarchy-plugin starter files are incomplete"; failed+=("$id"); continue;
              }
            ;;
          nixos-config)
            [ -f "$project/flake.nix" ] && [ -f "$project/hosts/example/configuration.nix" ] &&
              [ -f "$project/modules/README.md" ] && [ -x "$project/scripts/validate" ] || {
                echo "FAIL (scaffold files)"; echo "    nixos-config starter files are incomplete"; failed+=("$id"); continue;
              }
            ;;
        esac
        if ! (cd "$project" && iso devenv shell -- ./scripts/validate) >>"$root/$id.log" 2>&1; then
          echo "FAIL (scaffold validate)"; tail -30 "$root/$id.log" | sed 's/^/    /'; failed+=("$id"); continue
        fi
      fi
      if [ -n "$agents" ]; then
        if ! { [ -s "$project/AGENTS.md" ] && [ -s "$project/CLAUDE.md" ] &&
          [ -s "$project/.claude/skills/devenv/SKILL.md" ] &&
          jq -e '.mcpServers.devenv.command' "$project/.mcp.json" >/dev/null; }; then
          echo "FAIL (agent files)"; failed+=("$id"); continue
        fi
        # The file is the same for every template, so one real handshake is
        # enough: start what .mcp.json names, and hold stdin open until it answers.
        if [ "$id" = python ]; then
          mapfile -t mcp < <(jq -r '.mcpServers.devenv | .command, .args[]' "$project/.mcp.json")
          answer="$root/$id.mcp"
          : >"$answer"
          # shellcheck disable=SC2094  # polling the answer is the point
          (
            cd "$project"
            {
              echo '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"templates-check","version":"1"}}}'
              for _ in $(seq 60); do
                if jq -e 'select(.id == 1) | .result' "$answer" >/dev/null 2>&1; then break; fi
                sleep 1
              done
              echo '{"jsonrpc":"2.0","method":"notifications/initialized"}'
              echo '{"jsonrpc":"2.0","id":2,"method":"tools/list"}'
              for _ in $(seq 60); do
                if jq -e 'select(.id == 2)' "$answer" >/dev/null 2>&1; then break; fi
                sleep 1
              done
            } | iso timeout 90 "''${mcp[@]}" >>"$answer" 2>>"$root/$id.log"
          ) || true
          if ! jq -es 'any(.[]; .id == 1 and .result) and any(.[]; .id == 2 and (.result.tools | length) > 0)' "$answer" >/dev/null 2>&1; then
            echo "FAIL (mcp)"; tail -20 "$root/$id.log" | sed 's/^/    /'; failed+=("$id"); continue
          fi
        fi
      fi
      # flutter stands in for dart through `package`; prove it is on PATH.
      if [ "$id" = flutter ] && ! (cd "$root/p/$id" && iso devenv shell -- flutter --version) >>"$root/$id.log" 2>&1; then
        echo "FAIL (flutter --version)"; tail -20 "$root/$id.log" | sed 's/^/    /'; failed+=("$id"); continue
      fi
      echo ok
    done

    if [ "$before" != "$(sum)" ]; then
      echo "the real devenv allow list at $real_allowed changed during the check" >&2
      exit 1
    fi
    echo "allow list at $real_allowed unchanged"

    if [ ''${#failed[@]} -gt 0 ]; then
      echo "failed: ''${failed[*]}" >&2
      exit 1
    fi
    echo "all ''${#ids[@]} templates scaffold and evaluate"
  '';
}
