#!/usr/bin/env bash
set -euo pipefail
# Descarga los wallpapers del release del repo.
# Uso: scripts/download-wallpapers.sh [DEST_DIR]
DEST_DIR="${1:-$HOME/Pictures/Wallpapers}"
REPO_URL_DEFAULT="https://github.com/Lucifer516-sudoer/dotfiles-kde"
REPO_URL="${REPO_URL:-$REPO_URL_DEFAULT}"
ZIP_URL="${WALLPAPERS_URL:-$REPO_URL/releases/latest/download/wallpapers.zip}"

mkdir -p "$DEST_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Descargando wallpapers desde: $ZIP_URL"
if command -v curl >/dev/null 2>&1; then
  curl -fL --retry 3 -o "$TMP/wallpapers.zip" "$ZIP_URL"
else
  wget -O "$TMP/wallpapers.zip" "$ZIP_URL"
fi

echo "Extrayendo en: $DEST_DIR"
if command -v unzip >/dev/null 2>&1; then
  unzip -o "$TMP/wallpapers.zip" -d "$DEST_DIR" >/dev/null
else
  python3 -m zipfile -e "$TMP/wallpapers.zip" "$DEST_DIR"
fi

echo "Listo. Wallpapers en: $DEST_DIR"
