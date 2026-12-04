#!/usr/bin/env bash
# Bootstrap a bare exe.dev VM. Safe to run more than once.

set -Eeuo pipefail

WORKSPACE_DIR="${WORKSPACE_DIR:-/workspace}"
DOTFILES_BASE_URL="${DOTFILES_BASE_URL:-https://raw.githubusercontent.com/idreaminteractive/dotfiles}"
DOTFILES_REF="${DOTFILES_REF:-main}"
NVIM_REPO="${NVIM_REPO:-https://github.com/idreaminteractive/lazyvimstarter}"
TIDEWAVE_URL="${TIDEWAVE_URL:-https://github.com/tidewave-ai/tidewave_app/releases/latest/download/tidewave-cli-x86_64-unknown-linux-gnu}"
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

for cmd in curl git; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    printf 'error: %s is required.\n' "$cmd" >&2
    exit 1
  fi
done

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

log "Creating $WORKSPACE_DIR and installing project tools"
if [[ ! -d "$WORKSPACE_DIR" || ! -w "$WORKSPACE_DIR" ]]; then
  if [[ ! -e "$WORKSPACE_DIR" ]]; then
    mkdir -p "$WORKSPACE_DIR" 2>/dev/null || true
  fi

  if [[ ! -d "$WORKSPACE_DIR" || ! -w "$WORKSPACE_DIR" ]] && \
    command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    sudo mkdir -p "$WORKSPACE_DIR"
    sudo chown "$(id -u):$(id -g)" "$WORKSPACE_DIR"
  fi
fi

if [[ ! -d "$WORKSPACE_DIR" || ! -w "$WORKSPACE_DIR" ]]; then
  printf 'error: cannot create or write to %s.\n' "$WORKSPACE_DIR" >&2
  printf 'Set WORKSPACE_DIR to a writable directory (for example, $HOME/workspace).\n' >&2
  exit 1
fi

# mise use is idempotent: it creates mise.toml when needed, ensures all
# entries are present, and installs anything that is missing.
"$MISE_BIN" use --path "$WORKSPACE_DIR/mise.toml" \
  lsd@latest \
  zellij@latest \
  task@latest \
  neovim@latest

log "Installing bash aliases to $HOME/.bash_aliases"
# Use a local checkout when available; otherwise fetch from the repo so this
# script can still be piped in via `ssh ... 'bash -s'`.
find_local_bash_aliases() {
  local candidate
  if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    candidate="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/bash_aliases"
    if [[ -f "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  fi
  for candidate in "$WORKSPACE_DIR/dotfiles/bash_aliases" "$HOME/.dotfiles/bash_aliases"; do
    if [[ -f "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

if local_aliases="$(find_local_bash_aliases)"; then
  printf 'Using local bash_aliases from %s\n' "$local_aliases"
  cp "$local_aliases" "$HOME/.bash_aliases"
else
  aliases_tmp="$(mktemp)"
  if curl -fsSL --retry 3 --connect-timeout 10 \
    "$DOTFILES_BASE_URL/$DOTFILES_REF/bash_aliases" -o "$aliases_tmp"; then
    mv "$aliases_tmp" "$HOME/.bash_aliases"
  else
    rm -f "$aliases_tmp"
    warn "Could not download bash_aliases from $DOTFILES_BASE_URL ($DOTFILES_REF)."
  fi
fi
append_once "$HOME/.bashrc" "source ~/.bash_aliases" 'source ~/.bash_aliases'

log "Writing zellij config to $WORKSPACE_DIR/zellij"
# Use a local checkout when available; otherwise fetch from the repo so this
# script can still be piped in via `ssh ... 'bash -s'`.
find_local_zellij() {
  local candidate
  if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    candidate="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    if [[ -d "$candidate/zellij" ]]; then
      printf '%s\n' "$candidate/zellij"
      return 0
    fi
  fi
  for candidate in "$WORKSPACE_DIR/dotfiles/zellij" "$HOME/.dotfiles/zellij"; do
    if [[ -d "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

zellij_dir="$WORKSPACE_DIR/zellij"
zellij_files=(config.kdl layouts/editor.kdl layouts/terminal.kdl)
if local_zellij="$(find_local_zellij)"; then
  printf 'Using local zellij config from %s\n' "$local_zellij"
  mkdir -p "$zellij_dir"
  cp -a "$local_zellij/." "$zellij_dir/"
else
  tmp_zellij="$(mktemp -d)"
  fetched=1
  for file in "${zellij_files[@]}"; do
    mkdir -p "$tmp_zellij/$(dirname "$file")"
    if ! curl -fsSL --retry 3 --connect-timeout 10 \
      "$DOTFILES_BASE_URL/$DOTFILES_REF/zellij/$file" -o "$tmp_zellij/$file"; then
      warn "Could not download zellij/$file from $DOTFILES_BASE_URL ($DOTFILES_REF)."
      fetched=0
      break
    fi
  done
  if [[ "$fetched" -eq 1 ]]; then
    mkdir -p "$zellij_dir"
    cp -a "$tmp_zellij/." "$zellij_dir/"
  else
    warn "Leaving $zellij_dir unchanged."
  fi
  rm -rf "$tmp_zellij"
fi

if [[ -d "$zellij_dir" ]]; then
  mkdir -p "$HOME/.config"
  # Point zellij at the config so it is actually used.
  if [[ -L "$HOME/.config/zellij" || ! -e "$HOME/.config/zellij" ]]; then
    ln -sfn "$zellij_dir" "$HOME/.config/zellij"
  else
    warn "$HOME/.config/zellij already exists and is not a symlink; leaving it unchanged."
  fi
fi

log "Installing Neovim config"
if [[ -d "$HOME/.config/nvim/.git" ]]; then
  if ! git -C "$HOME/.config/nvim" pull --ff-only; then
    warn "Could not update $HOME/.config/nvim; leaving it as-is."
  fi
elif [[ -e "$HOME/.config/nvim" ]]; then
  warn "$HOME/.config/nvim exists and is not a git checkout; leaving it unchanged."
else
  mkdir -p "$HOME/.config"
  if ! git clone "$NVIM_REPO" "$HOME/.config/nvim"; then
    warn "Could not clone $NVIM_REPO."
  fi
fi

log "Installing tidewave CLI"
mkdir -p "$HOME/.local/bin"
tidewave_tmp="$(mktemp)"
if curl -fL --retry 3 --connect-timeout 10 "$TIDEWAVE_URL" -o "$tidewave_tmp"; then
  mv "$tidewave_tmp" "$HOME/.local/bin/tidewave"
  chmod +x "$HOME/.local/bin/tidewave"
else
  rm -f "$tidewave_tmp"
  warn "Could not download the tidewave CLI from $TIDEWAVE_URL."
fi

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
printf 'Workspace config: %s/mise.toml\n' "$WORKSPACE_DIR"
printf 'Bash aliases:     %s (sourced from ~/.bashrc)\n' "$HOME/.bash_aliases"
printf 'Zellij config:    %s/zellij (linked from ~/.config/zellij)\n' "$WORKSPACE_DIR"
printf 'Neovim config:    %s\n' "$HOME/.config/nvim"
printf 'Tidewave CLI:     %s\n' "$HOME/.local/bin/tidewave"
printf 'Open a new shell (or run: source ~/.bashrc) to activate mise and its shims.\n'
