#!/usr/bin/env bash
set -euo pipefail
# Descarga los wallpapers del release del repo.
# Uso: scripts/download-wallpapers.sh [DEST_DIR]

DEST_DIR="${1:-$HOME/Pictures/Wallpapers}"
REPO_URL_DEFAULT="https://github.com/Lucifer5421/dotfiles-kde"
REPO_URL="${REPO_URL:-$REPO_URL_DEFAULT}"
BASE_URL="$REPO_URL/releases/latest/download"

mkdir -p "$DEST_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

download() {
  local url="$1" out="$2"
  echo "Descargando: $url"
  if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 -o "$out" "$url"
  else
    wget -O "$out" "$url"
  fi
}

extract_zip() {
  local zip="$1"
  echo "Extrayendo en: $DEST_DIR"
  if command -v unzip >/dev/null 2>&1; then
    unzip -o "$zip" -d "$DEST_DIR" >/dev/null
  else
    python3 -m zipfile -e "$zip" "$DEST_DIR"
  fi
}

# 1) Intentar un solo archivo wallpapers.zip
if download "$BASE_URL/wallpapers.zip" "$TMP/wallpapers.zip" 2>/dev/null; then
  extract_zip "$TMP/wallpapers.zip"
  echo "Listo. Wallpapers en: $DEST_DIR"
  exit 0
fi

echo "No se encontró wallpapers.zip único, buscando partes..."
# 2) Intentar partes: wallpapers.zip.part-00, part-01, ...
n=0
while true; do
  part=$(printf "wallpapers.zip.part-%02d" "$n")
  url="$BASE_URL/$part"
  if command -v curl >/dev/null 2>&1; then
    if ! curl -fL --retry 3 -o "$TMP/$part" "$url" 2>/dev/null; then
      rm -f "$TMP/$part"
      break
    fi
  else
    if ! wget -O "$TMP/$part" "$url" 2>/dev/null; then
      rm -f "$TMP/$part"
      break
    fi
  fi
  echo "  OK: $part"
  n=$((n+1))
done

if [[ "$n" -eq 0 ]]; then
  echo "ERROR: No se encontró el release de wallpapers (404)." >&2
  echo "Aún no se ha publicado wallpapers.zip en: $REPO_URL/releases" >&2
  echo "Vuelve a intentarlo más tarde." >&2
  exit 1
fi

echo "Uniendo $n partes..."
cat "$TMP"/wallpapers.zip.part-* > "$TMP/wallpapers.zip"
extract_zip "$TMP/wallpapers.zip"
echo "Listo. Wallpapers en: $DEST_DIR"
