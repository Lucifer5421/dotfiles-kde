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
if ! have sqlite3; then
  fail "biblioteca Waywallen (sqlite3 no disponible)"
elif [[ ! -f "$WW_DB" ]]; then
  fail "biblioteca Waywallen (DB no encontrada: $WW_DB)"
else
  WW_IMG_PID="$(sqlite3 "$WW_DB" "SELECT id FROM source_plugin WHERE name='image';" 2>/dev/null || echo '')"
  WW_LIB=0
  if [[ -n "$WW_IMG_PID" ]]; then
    WW_LIB="$(sqlite3 "$WW_DB" "SELECT count(*) FROM library WHERE path='$HOME/Pictures/Wallpapers' AND plugin_id=$WW_IMG_PID;" 2>/dev/null || echo 0)"
  fi
  if [[ "$WW_LIB" -ge 1 ]]; then
    ok "biblioteca Waywallen (ruta $HOME/Pictures/Wallpapers con plugin image)"
  else
    fail "biblioteca Waywallen (falta fila de biblioteca image para $HOME/Pictures/Wallpapers)"
  fi
  WW_ITEMS="$(sqlite3 "$WW_DB" 'SELECT count(*) FROM item;' 2>/dev/null || echo 0)"
  if [[ "${WW_ITEMS:-0}" -ge 1 ]]; then ok "Waywallen indexa fondos ($WW_ITEMS items)"; else fail "Waywallen indexa fondos (0 items; ejecuta scripts/setup_waywallen_library.sh o abre Waywallen para indexar)"; fi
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
chk_file "$HOME/.local/share/applications/net.local.wallpaper_picker.sh.desktop" "launcher panal de fondos (Ctrl+Meta)"
chk_file "$HOME/.local/share/applications/kitty.desktop" "launcher kitty (Ctrl+Enter)"
chk_file "$HOME/.local/share/applications/glassy-music.desktop" "launcher glassy-music (Ctrl+Shift+X)"

echo
echo "--- Atajos (kglobalshortcutsrc) ---"
KS="$HOME/.config/kglobalshortcutsrc"
chk_file "$KS" "kglobalshortcutsrc"
if [[ -f "$KS" ]]; then
  check_kglobalshortcut_src() {
    local group="$1" expected="$2"
    if grep -q "^\[services\]\[${group}\]" "$KS" && grep -A1 "^\[services\]\[${group}\]" "$KS" | grep -q "^_launch=${expected}\$"; then
      ok "$group -> $expected"
    else
      fail "$group -> $expected (busca _launch=$expected en [services][${group}])"
    fi
  }
  if grep -q "^'Selector de fondos (Waywallen)'" "$KS"; then
    fail "entrada suelta inválida en [services]"
  else
    ok "sin entradas sueltas inválidas en [services]"
  fi
  check_kglobalshortcut_src "net.local.wallpaper_picker.sh.desktop" "Meta+Control"
  check_kglobalshortcut_src "kitty.desktop" "Ctrl+Return"
  check_kglobalshortcut_src "org.kde.dolphin.desktop" "Meta+E"
  check_kglobalshortcut_src "glassy-music.desktop" "Ctrl+Shift+X"
  check_kglobalshortcut_src "brave-browser.desktop" "Alt+R"
fi

# Comprobación en vivo (D-Bus) de los atajos ya cargados en KWin.
# Ctrl+Meta normalizado = 285212705 (0x11000021); Meta+E = 268435525.
if command -v busctl >/dev/null 2>&1; then
  OUT="$(busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel getGlobalShortcutsByKey i 285212705 2>/dev/null || true)"
  if echo "$OUT" | grep -q "net.local.wallpaper_picker.sh.desktop" && ! echo "$OUT" | grep -q "net.local.select_wallpaper.sh.desktop"; then
    ok "Ctrl+Meta (285212705) registrado en vivo -> net.local.wallpaper_picker.sh.desktop"
  else
    fail "Ctrl+Meta (285212705) no registrado en vivo para net.local.wallpaper_picker.sh.desktop"
  fi
  OUT2="$(busctl --user call org.kde.kglobalaccel /kglobalaccel org.kde.KGlobalAccel getGlobalShortcutsByKey i 268435525 2>/dev/null || true)"
  if echo "$OUT2" | grep -q "org.kde.dolphin.desktop"; then
    ok "Meta+E (268435525) registrado en vivo -> org.kde.dolphin.desktop"
  else
    fail "Meta+E (268435525) no registrado en vivo para org.kde.dolphin.desktop"
  fi
else
  echo "  [SKIP] busctl no disponible; no se puede comprobar en vivo"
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
  if [[ -f "${XDG_CACHE_HOME:-$HOME/.cache}/waywallen-renderer-broken" ]]; then
    RENDERER_BROKEN=1
  fi
  for f in "$WW_LOG" /tmp/ww-daemon.log; do
    if [[ -f "$f" ]] && grep -qE 'ww_bridge_pool_create failed|retained start failed|drm render-node query failed|drm_render_fd=-1' "$f" 2>/dev/null; then
      RENDERER_BROKEN=1
    fi
  done
  if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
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
    fail "plugin activo en Plasma ($(echo "$PLUG" | tr '\n' ' ') — debería ser org.waywallen.kde; ejecuta Ctrl+Meta una vez o elige un fondo en el selector de panal)"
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
