#!/usr/bin/env bash
# Verify every piece of the dotfiles-kde setup. Read-only.
# Usage: scripts/verify.sh [--no-fail]
set -uo pipefail

PASS=0
FAIL=0
FAILED=()

ok()   { printf '  [OK]   %s\n' "$1"; PASS=$((PASS+1)); }
fail() { printf '  [FAIL] %s\n' "$1"; FAIL=$((FAIL+1)); FAILED+=("$1"); }
have() { command -v "$1" >/dev/null 2>&1; }
chk_file() { [[ -f "$1" ]] && ok "$2" || fail "$2 (falta: $1)"; }
chk_dir()  { [[ -d "$1" ]] && ok "$2" || fail "$2 (falta: $1)"; }
chk_exec() { [[ -x "$1" ]] && ok "$2" || fail "$2 (no ejecutable: $1)"; }
chk_cmd()  { have "$1" && ok "$2" || fail "$2 (no en PATH: $1)"; }

echo "=== Dotfiles KDE verification ==="
echo "Usuario: $USER | Home: $HOME | Distro: $(. /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-desconocida}")"
echo

echo "--- Dependencias base ---"
chk_cmd curl "curl"
chk_cmd unzip "unzip"
chk_cmd python3 "python3"
chk_cmd git "git"
chk_cmd sudo "sudo"
chk_cmd flatpak "flatpak"
chk_cmd sqlite3 "sqlite3 (o sqlite)"
have sqlite3 || chk_cmd sqlite "sqlite"
chk_cmd magick "ImageMagick (magick)"
have magick || chk_cmd convert "ImageMagick (convert)"
chk_cmd qdbus6 "qdbus6"
have qdbus6 || chk_cmd qdbus "qdbus"
chk_cmd kwriteconfig6 "kwriteconfig6"
have kwriteconfig6 || chk_cmd kwriteconfig5 "kwriteconfig5"
chk_cmd kde-material-you-colors "kde-material-you-colors"
if have flatpak; then
  flatpak info org.waywallen.waywallen >/dev/null 2>&1 && ok "Waywallen (flatpak)" || fail "Waywallen (flatpak) no instalado"
  flatpak remotes --columns=name 2>/dev/null | grep -qx flathub && ok "Flathub remote" || fail "Flathub remote"
  flatpak override --user --show org.waywallen.waywallen 2>/dev/null | grep -q "Pictures/Wallpapers" && \
    ok "acceso Flatpak a Pictures/Wallpapers" || fail "acceso Flatpak a Pictures/Wallpapers"
fi
WW_DB="$HOME/.var/app/org.waywallen.waywallen/data/waywallen/waywallen-v2.db"
if have sqlite3 && [[ -f "$WW_DB" ]]; then
  WW_ITEMS="$(sqlite3 "$WW_DB" 'SELECT count(*) FROM item;' 2>/dev/null || echo 0)"
  if [[ "${WW_ITEMS:-0}" -ge 50 ]]; then ok "biblioteca Waywallen indexada ($WW_ITEMS fondos)"; else fail "biblioteca Waywallen indexada ($WW_ITEMS fondos; ejecuta select_wallpaper.sh)"; fi
fi
if have pacman; then
  have yay && ok "AUR helper (yay)" || (have paru && ok "AUR helper (paru)" || fail "AUR helper (yay/paru) — necesario para paquetes AUR")
fi

echo
echo "--- Scripts del selector de fondos ---"
for s in select_wallpaper.sh wallpaper_colors.sh wallpaper_picker.sh wallpaper_picker.py wallpaper_picker_rofi.sh; do
  chk_exec "$HOME/.local/bin/$s" "~/.local/bin/$s"
done
for s in select_wallpaper.sh wallpaper_colors.sh wallpaper_picker.sh wallpaper_picker_rofi.sh; do
  [[ -f "$HOME/.local/bin/$s" ]] && bash -n "$HOME/.local/bin/$s" 2>/dev/null && ok "sintaxis $s" || fail "sintaxis $s"
done
chk_file "$HOME/.local/lib/dotfiles-kde/askpass.sh" "helper askpass (sudo no interactivo)"
chk_file "$HOME/.config/autostart/org.waywallen.waywallen.desktop" "autostart Waywallen"

echo
echo "--- Launchers .desktop ---"
chk_file "$HOME/.local/share/applications/net.local.select_wallpaper.sh.desktop" "launcher selector (Ctrl+Meta)"
chk_file "$HOME/.local/share/applications/kitty.desktop" "launcher kitty (Ctrl+Enter)"
chk_file "$HOME/.local/share/applications/glassy-music.desktop" "launcher glassy-music (Ctrl+Shift+X)"

echo
echo "--- Atajos (kglobalshortcutsrc) ---"
KS="$HOME/.config/kglobalshortcutsrc"
chk_file "$KS" "kglobalshortcutsrc"
if [[ -f "$KS" ]]; then
  grep -q "Ctrl+Meta" "$KS" && ok "Ctrl+Meta -> selector de fondos" || fail "Ctrl+Meta -> selector de fondos"
  grep -q "Ctrl+Return" "$KS" && ok "Ctrl+Enter -> Kitty" || fail "Ctrl+Enter -> Kitty"
  grep -q "Meta+E" "$KS" && ok "Meta+E -> Dolphin" || fail "Meta+E -> Dolphin"
  grep -q "Ctrl+Shift+X" "$KS" && ok "Ctrl+Shift+X -> Glassy Music" || fail "Ctrl+Shift+X -> Glassy Music"
  grep -q "Alt+R" "$KS" && ok "Alt+R -> Brave" || fail "Alt+R -> Brave"
fi

echo
echo "--- Configs KDE / layout / tema ---"
for f in kglobalshortcutsrc kwinrc kcminputrc ksmserverrc powermanagementprofilesrc \
         plasma-org.kde.plasma.desktop-appletsrc plasmashellrc plasmarc kdeglobals ksplashrc; do
  chk_file "$HOME/.config/$f" "~/.config/$f"
done
chk_file "$HOME/.config/gtk-3.0/settings.ini" "GTK3 settings.ini"
if [[ -f "$HOME/.config/kwinrc" ]]; then
  grep -q "poloniumEnabled=true" "$HOME/.config/kwinrc" && ok "Polonium habilitado en kwinrc" || fail "Polonium NO habilitado en kwinrc"
fi

echo
echo "--- Plasmoids / tema / iconos / cursor ---"
chk_dir "$HOME/.local/share/plasma/plasmoids/AndromedaLauncher" "plasmoid AndromedaLauncher"
chk_dir "$HOME/.local/share/plasma/plasmoids/com.mike.timestats" "plasmoid com.mike.timestats"
chk_dir "$HOME/.local/share/plasma/wallpapers/org.waywallen.kde" "plugin wallpaper org.waywallen.kde"
# Runtime check: if Plasma is running, the active desktop must use Waywallen
# (otherwise selecting an image in Ctrl+Meta does not display it).
if have qdbus6 || have qdbus; then
  QDBUS="$(command -v qdbus6 || command -v qdbus)"
  PLUG="$("$QDBUS" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript \
    'var ds = desktops(); for (var i = 0; i < ds.length; i++) print(ds[i].wallpaperPlugin);' 2>/dev/null || true)"
  WW_LOG="${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-selector.log"
  RENDERER_BROKEN=0
  if [[ -f "$WW_LOG" ]] && grep -qE 'ww_bridge_pool_create failed|retained start failed|drm render-node query failed' "$WW_LOG"; then
    RENDERER_BROKEN=1
  fi
  FALLBACK_IMG=""
  if [[ -f "$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" ]]; then
    FALLBACK_IMG="$(grep -m1 '^Image=file:///' "$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc" | sed 's#^Image=file://##' || true)"
  fi
  if [[ -z "$PLUG" ]]; then
    echo "  [SKIP] plugin activo en Plasma (sesión gráfica no disponible)"
  elif grep -q "org.waywallen.kde" <<<"$PLUG" && ! grep -qv "org.waywallen.kde" <<<"$PLUG"; then
    ok "plugin activo en Plasma ($(echo "$PLUG" | tr '\n' ' '))"
  elif [[ "$RENDERER_BROKEN" == 1 && -n "$FALLBACK_IMG" && -f "$FALLBACK_IMG" ]]; then
    ok "fallback directo activo en Plasma ($(echo "$PLUG" | tr '\n' ' ') → ${FALLBACK_IMG##*/}; sin DRM/Vulkan para Waywallen)"
  else
    fail "plugin activo en Plasma ($(echo "$PLUG" | tr '\n' ' ') — debería ser org.waywallen.kde; ejecuta Ctrl+Meta una vez o select_wallpaper.sh)"
  fi
fi
chk_dir "$HOME/.local/share/plasma/desktoptheme/Ant-Dark" "tema plasma Ant-Dark"
chk_dir "$HOME/.local/share/plasma/look-and-feel/archsimpleblue" "look-and-feel/splash archsimpleblue"
chk_dir "$HOME/.icons/ArchCursorTheme" "cursor ArchCursorTheme"
chk_dir "$HOME/.local/share/icons/Vivid-Glassy-Dark-Icons" "iconos Vivid-Glassy-Dark-Icons"

echo
echo "--- Tiling (Polonium) ---"
if have pacman; then
  pacman -Q kwin-polonium-git >/dev/null 2>&1 && ok "paquete kwin-polonium-git" || fail "paquete kwin-polonium-git"
fi
if [[ -f "$HOME/.local/share/kwin/scripts/polonium/metadata.json" || -f /usr/share/kwin/scripts/polonium/contents/code/main.js ]]; then
  ok "script KWin Polonium instalado"
else
  fail "script KWin Polonium no encontrado"
fi

echo
echo "--- Terminal (Kitty + zsh + fastfetch) ---"
for f in kitty.conf kde.conf rice.conf colors.conf current-theme.conf session-config.sh; do
  chk_file "$HOME/.config/kitty/$f" "kitty/$f"
done
for f in .zshrc .p10k.zsh .zshenv; do
  chk_file "$HOME/$f" "$f"
done
chk_file "$HOME/.config/fastfetch/config.jsonc" "fastfetch/config.jsonc"
chk_cmd kitty "kitty"
chk_cmd zsh "zsh"

echo
echo "--- Aplicaciones ---"
chk_cmd dolphin "Dolphin"
chk_cmd spectacle "Spectacle"
have brave || have brave-browser && ok "Brave" || fail "Brave"
chk_exec "$HOME/.local/bin/glassy-music" "Glassy Music (~/.local/bin/glassy-music)"

echo
echo "--- Wallpapers ---"
WP_COUNT=$(find "$HOME/Pictures/Wallpapers" -maxdepth 2 -type f 2>/dev/null | wc -l)
if [[ "$WP_COUNT" -ge 100 ]]; then ok "Wallpapers ($WP_COUNT archivos)"; else fail "Wallpapers ($WP_COUNT archivos; esperados cientos)"; fi

echo
echo "========================================="
echo "RESULTADO: $PASS OK / $FAIL FAIL"
if [[ "$FAIL" -gt 0 ]]; then
  echo "Fallos:"
  for f in "${FAILED[@]}"; do echo "  - $f"; done
  echo "Log del instalador: /tmp/dotfiles-kde-install.log"
fi
echo "========================================="
[[ "${1:-}" == "--no-fail" || "$FAIL" -eq 0 ]]
