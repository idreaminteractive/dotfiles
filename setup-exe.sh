#!/usr/bin/env bash
# Bootstrap a bare exe.dev VM. Safe to run more than once.

set -Eeuo pipefail

PROJECTS_DIR="${PROJECTS_DIR:-$HOME/projects}"
REFLECTION_URL="https://reflection.int.exe.xyz"

log() {
  printf '\n==> %s\n' "$*"
}

warn() {
  printf 'warning: %s\n' "$*" >&2
}

append_once() {
  local file="$1"
  local marker="$2"
  local line="$3"

  touch "$file"
  if ! grep -Fq "$marker" "$file"; then
    printf '\n# Added by setup-exe.sh\n%s\n' "$line" >>"$file"
  fi
}

if [[ ! -d /exe.dev ]]; then
  printf 'error: setup-exe.sh is intended to run inside an exe.dev VM.\n' >&2
  exit 1
fi

if ! command -v curl >/dev/null 2>&1; then
  printf 'error: curl is required.\n' >&2
  exit 1
fi

log "Installing mise"
if command -v mise >/dev/null 2>&1; then
  MISE_BIN="$(command -v mise)"
elif [[ -x "$HOME/.local/bin/mise" ]]; then
  MISE_BIN="$HOME/.local/bin/mise"
else
  curl -fsSL https://mise.run | sh
  MISE_BIN="$HOME/.local/bin/mise"
fi

if [[ ! -x "$MISE_BIN" ]]; then
  printf 'error: mise installation did not produce an executable at %s.\n' "$MISE_BIN" >&2
  exit 1
fi

export PATH="$HOME/.local/bin:$PATH"
append_once "$HOME/.bashrc" "mise activate bash" \
  'eval "$(~/.local/bin/mise activate bash)"'
"$MISE_BIN" --version

log "Creating $PROJECTS_DIR and installing project tools"
mkdir -p "$PROJECTS_DIR"
# mise use is idempotent: it creates mise.toml when needed, ensures all three
# entries are present, and installs anything that is missing.
"$MISE_BIN" use --path "$PROJECTS_DIR/mise.toml" \
  zellij@latest \
  task@latest \
  neovim@latest

log "Checking exe.dev integrations"
if ! command -v python3 >/dev/null 2>&1; then
  warn "python3 is unavailable; cannot inspect attached integrations."
  warn "Check bb and GitHub at https://exe.dev/integrations."
elif ! reflection="$(curl -fsSL --max-time 15 "$REFLECTION_URL/integrations")"; then
  warn "Could not read $REFLECTION_URL/integrations."
  warn "Check that the reflection integration is attached to this VM."
else
  if ! integrations="$(printf '%s' "$reflection" | python3 -c '
import json
import sys

try:
    found = json.load(sys.stdin).get("integrations", [])
except (ValueError, AttributeError):
    sys.exit(1)

for integration in found:
    if isinstance(integration, dict):
        print(integration.get("type", "?") + ":" + integration.get("name", "?"))
')"; then
    warn "The reflection integration returned an unrecognized response."
  else
    if grep -Fxq "http-proxy:bb" <<<"$integrations"; then
      printf 'bb proxy: attached (https://bb.int.exe.xyz/)\n'
    else
      warn "The bb proxy integration is not attached to this VM."
      printf '  To attach it to all your VMs, run this from your local machine:\n' >&2
      printf '  ssh exe.dev integrations attach bb auto:all\n' >&2
    fi

    if grep -q '^github:' <<<"$integrations"; then
      printf 'GitHub: attached (https://github.int.exe.xyz/)\n'
      export GH_HOST="github.int.exe.xyz"
      append_once "$HOME/.bashrc" "GH_HOST=github.int.exe.xyz" \
        "export GH_HOST=github.int.exe.xyz"
    else
      warn "No GitHub integration is attached to this VM."
      printf '  Link GitHub and create a repository integration at:\n' >&2
      printf '  https://exe.dev/integrations\n' >&2
      printf '  Then attach it to this VM (or auto:all) from your local machine.\n' >&2
    fi
  fi
fi

log "Setup complete"
printf 'Project config: %s/mise.toml\n' "$PROJECTS_DIR"
printf 'Open a new shell (or run: source ~/.bashrc) to activate mise and its shims.\n'
