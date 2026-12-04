#!/usr/bin/env bash
# Bootstrap a bare exe.dev VM. Safe to run more than once.

set -Eeuo pipefail

WORKSPACE_DIR="${WORKSPACE_DIR:-/workspace}"
DOTFILES_BASE_URL="${DOTFILES_BASE_URL:-https://raw.githubusercontent.com/idreaminteractive/dotfiles}"
DOTFILES_REF="${DOTFILES_REF:-main}"
NVIM_REPO="${NVIM_REPO:-https://github.com/idreaminteractive/lazyvimstarter}"
TIDEWAVE_URL="${TIDEWAVE_URL:-https://github.com/tidewave-ai/tidewave_app/releases/latest/download/tidewave-cli-x86_64-unknown-linux-gnu}"
REFLECTION_URL="https://reflection.int.exe.xyz"
LSD_VERSION="${LSD_VERSION:-}"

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

# Use a local checkout when available; otherwise fetch from the repo so this
# script can still be piped in via `ssh ... 'bash -s'`.
find_local_dotfile() {
  local rel="$1"
  local candidate

  if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
    candidate="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$rel"
    if [[ -f "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  fi
  for candidate in "$WORKSPACE_DIR/dotfiles/$rel" "$HOME/.dotfiles/$rel"; do
    if [[ -f "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

# install_dotfile <repo-relative-path> <destination>
install_dotfile() {
  local rel="$1"
  local dest="$2"
  local src
  local tmp

  mkdir -p "$(dirname "$dest")"
  if src="$(find_local_dotfile "$rel")"; then
    printf 'Using local %s from %s\n' "$rel" "$src"
    cp "$src" "$dest"
    chmod 0644 "$dest"
    return 0
  fi

  tmp="$(mktemp)"
  if curl -fsSL --retry 3 --connect-timeout 10 \
    "$DOTFILES_BASE_URL/$DOTFILES_REF/$rel" -o "$tmp"; then
    mv "$tmp" "$dest"
    chmod 0644 "$dest"
    return 0
  fi

  rm -f "$tmp"
  warn "Could not download $rel from $DOTFILES_BASE_URL ($DOTFILES_REF)."
  return 1
}

# install_tarball_bin <tarball-url> <binary-name> [destination-dir]
install_tarball_bin() {
  local url="$1"
  local bin="$2"
  local dest_dir="${3:-$HOME/.local/bin}"
  local tmp
  local found

  tmp="$(mktemp -d)"
  if ! curl -fsSL --retry 3 --connect-timeout 10 "$url" -o "$tmp/download.tar.gz"; then
    rm -rf "$tmp"
    return 1
  fi
  if ! tar -xzf "$tmp/download.tar.gz" -C "$tmp"; then
    rm -rf "$tmp"
    return 1
  fi

  found="$(find "$tmp" -maxdepth 2 -type f -name "$bin" -print -quit)"
  if [[ -z "$found" ]]; then
    rm -rf "$tmp"
    return 1
  fi

  mkdir -p "$dest_dir"
  install -m 0755 "$found" "$dest_dir/$bin"
  rm -rf "$tmp"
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
  zellij@latest \
  task@latest \
  neovim@latest \
  lazygit@latest

log "Installing lsd and starship to $HOME/.local/bin"
mkdir -p "$HOME/.local/bin"
case "$(uname -m)" in
  x86_64 | amd64) linux_arch="x86_64" ;;
  aarch64 | arm64) linux_arch="aarch64" ;;
  *) linux_arch="" ;;
esac

if [[ -z "$linux_arch" ]]; then
  warn "Unsupported architecture $(uname -m); skipping lsd and starship."
else
  if [[ -x "$HOME/.local/bin/lsd" ]]; then
    printf 'lsd already installed at %s\n' "$HOME/.local/bin/lsd"
  else
    if [[ -z "$LSD_VERSION" ]]; then
      LSD_VERSION="$(curl -fsSL --retry 3 --connect-timeout 10 \
        https://api.github.com/repos/lsd-rs/lsd/releases/latest 2>/dev/null |
        sed -n 's/^[[:space:]]*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' |
        head -n 1 || true)"
    fi
    LSD_VERSION="${LSD_VERSION:-v1.2.0}"
    lsd_url="https://github.com/lsd-rs/lsd/releases/download/$LSD_VERSION/lsd-$LSD_VERSION-$linux_arch-unknown-linux-gnu.tar.gz"
    if install_tarball_bin "$lsd_url" lsd; then
      printf 'lsd installed at %s\n' "$HOME/.local/bin/lsd"
    else
      warn "Could not install lsd from $lsd_url."
    fi
  fi

  if [[ -x "$HOME/.local/bin/starship" ]]; then
    printf 'starship already installed at %s\n' "$HOME/.local/bin/starship"
  else
    starship_url="https://github.com/starship/starship/releases/latest/download/starship-$linux_arch-unknown-linux-gnu.tar.gz"
    if install_tarball_bin "$starship_url" starship; then
      printf 'starship installed at %s\n' "$HOME/.local/bin/starship"
    else
      warn "Could not install starship from $starship_url."
    fi
  fi
fi

log "Installing bash aliases to $HOME/.bash_aliases"
install_dotfile "bash_aliases" "$HOME/.bash_aliases" || true
append_once "$HOME/.bashrc" "source ~/.bash_aliases" 'source ~/.bash_aliases'

log "Installing starship config and bash integration"
install_dotfile "starship.toml" "$HOME/.config/starship.toml" ||
  warn "Leaving starship config unchanged."
if [[ -x "$HOME/.local/bin/starship" ]]; then
  append_once "$HOME/.bashrc" 'starship init bash' 'eval "$(starship init bash)"'
else
  warn "starship binary is missing; skipping shell integration."
fi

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
printf 'Starship:         %s/.local/bin/starship (sourced from ~/.bashrc)\n' "$HOME"
printf 'Zellij config:    %s/zellij (linked from ~/.config/zellij)\n' "$WORKSPACE_DIR"
printf 'Neovim config:    %s\n' "$HOME/.config/nvim"
printf 'Tidewave CLI:     %s\n' "$HOME/.local/bin/tidewave"
printf 'Open a new shell (or run: source ~/.bashrc) to activate mise and its shims.\n'
