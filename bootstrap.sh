#!/usr/bin/env bash
# One-line bootstrap:
#   curl -fsSL https://raw.githubusercontent.com/Lucifer5421/dotfiles-kde/main/bootstrap.sh | bash
# With non-interactive sudo (SSH / VirtualBox):
#   SUDO_PASS='...' bash -c 'curl -fsSL https://raw.githubusercontent.com/Lucifer5421/dotfiles-kde/main/bootstrap.sh | bash'
set -euo pipefail

REPO_URL="${REPO_URL:-https://github.com/Lucifer5421/dotfiles-kde.git}"
DEST="${DOTFILES_DIR:-$HOME/dotfiles-kde}"

have() { command -v "$1" >/dev/null 2>&1; }

if ! have git; then
  echo "ERROR: git no está instalado (instálalo antes: sudo pacman -S git / sudo dnf install git / sudo apt install git)." >&2
  exit 1
fi

if [[ -d "$DEST/.git" ]]; then
  echo "Repo existente en $DEST; actualizando..."
  git -C "$DEST" pull --ff-only
else
  echo "Clonando $REPO_URL en $DEST..."
  git clone --depth 1 "$REPO_URL" "$DEST"
fi

chmod +x "$DEST/autoinstall.sh" "$DEST/install.sh" "$DEST/scripts/"*.sh "$DEST/local/bin/"* 2>/dev/null || true
exec bash "$DEST/autoinstall.sh" "$@"
