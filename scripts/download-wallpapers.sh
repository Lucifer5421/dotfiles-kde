#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
[[ -f "$SCRIPT_DIR/../lib/askpass.sh" ]] && source "$SCRIPT_DIR/../lib/askpass.sh"
# Descarga los wallpapers del release del repo.
# Uso: scripts/download-wallpapers.sh [DEST_DIR]

DEST_DIR="${1:-$HOME/Pictures/Wallpapers}"
REPO_URL_DEFAULT="https://github.com/Lucifer5421/dotfiles-kde"
REPO_URL="${REPO_URL:-$REPO_URL_DEFAULT}"
BASE_URL="$REPO_URL/releases/latest/download"

have() { command -v "$1" >/dev/null 2>&1; }
pm_detect() { if have pacman; then echo pacman; elif have dnf; then echo dnf; elif have apt-get; then echo apt; else echo unknown; fi; }

ask_install() {
  local msg="$1"
  if have kdialog; then kdialog --title "Dotfiles KDE" --yesno "$msg"
  elif have zenity; then zenity --question --title="Dotfiles KDE" --text="$msg" --width=420
  else
    printf '%s [s/N]: ' "$msg" >&2
    read -r ans
    [[ "$ans" =~ ^[sSyY]$ ]]
  fi
}

install_pkgs() {
  local pm; pm=$(pm_detect)
  local pkgs=("$@")
  case "$pm" in
    pacman) sudo pacman -S --needed --noconfirm "${pkgs[@]}" ;;
    dnf)    sudo dnf install -y "${pkgs[@]}" ;;
    apt)    sudo apt-get update && sudo apt-get install -y "${pkgs[@]}" ;;
    *) return 1 ;;
  esac
}

ensure_downloader() {
  if have curl || have wget; then return 0; fi
  if ask_install "Falta 'curl/wget' (necesario para descargar).\n\n¿Quieres instalar curl ahora?"; then
    install_pkgs curl || true
  fi
  have curl || have wget
}

ensure_unzip() {
  if have unzip || have python3; then return 0; fi
  if ask_install "Falta 'unzip' o 'python3' para extraer los wallpapers.\n\n¿Quieres instalar unzip ahora?"; then
    install_pkgs unzip || true
  fi
  have unzip || have python3
}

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

ensure_downloader || { echo "ERROR: necesitas curl o wget instalado." >&2; exit 1; }
ensure_unzip || { echo "ERROR: necesitas unzip o python3 para extraer." >&2; exit 1; }

mkdir -p "$DEST_DIR"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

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
