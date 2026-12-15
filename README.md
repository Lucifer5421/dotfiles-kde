# dotfiles-kde (KDE Plasma)

Mis configuraciones de **KDE Plasma** (portables para Fedora / Ubuntu / Arch) + un instalador con ventana para elegir qué instalar.

> El selector de fondos (Waywallen + colores Material You) es **obligatorio** en el instalador porque mis scripts lo necesitan. El resto es opcional (preseleccionado) y lo puedes desmarcar.

## 🎬 Demo

[▶ Ver video completo (mp4)](assets/dotfile.mp4)

<video src="assets/dotfile-preview.mp4" controls width="900"></video>

> Si el preview no carga, abre el [video completo (mp4)](assets/dotfile.mp4) o el [webm](assets/dotfile.webm).

## ⌨️ Atajos de teclado

| Atajo | Acción |
|---|---|
| `Ctrl + Meta` | **Selector de fondos** (abre Waywallen y aplica colores Material You automáticamente) — *obligatorio* |
| `Meta + E` | **Gestor de archivos** (Dolphin) |
| `Ctrl + Enter` | Abrir **Kitty** (terminal) |
| `Alt + R` | Abrir **Brave** (opcional) |
| `Ctrl + Shift + X` | Abrir Glassy Music (opcional, si lo usas) |

### Atajos dentro de Kitty (incluidos en mi config)
- `Ctrl + Shift + H` — buscar en el historial (scrollback)
- `Ctrl + Shift + P` luego `U` — hints para abrir URLs
- `Ctrl + Shift + P` luego `F` — hints para copiar rutas
- `Ctrl + Shift + L` — cambiar layout
- `Ctrl + Flechas` — moverte entre splits
- `Ctrl + +/- / 0` — zoom de fuente

## 🖼️ Selector de fondos (cómo funciona)

Scripts en `local/bin/`:

- `select_wallpaper.sh` — abre Waywallen y vigila el cambio de wallpaper; cuando cambias, aplica colores.
- `wallpaper_colors.sh` — lee el wallpaper seleccionado desde la DB de Waywallen y ejecuta `kde-material-you-colors` para generar el esquema Material You.
- `wallpaper_picker.py` / `wallpaper_picker.sh` / `wallpaper_picker_rofi.sh` — selector visual alternativo (panal / rofi).

**Dependencias (el instalador las instala):** `flatpak`, `org.waywallen.waywallen`, `kde-material-you-colors`, ImageMagick (`convert`), `sqlite3`, `qdbus`/`qt tools`, `python-gobject`, `gtk3`, `gtk-layer-shell`.

> Nota: Waywallen se instala por Flatpak (Flathub). En distros no-Arch, `kde-material-you-colors` puede instalarse vía `pip --user`.

## 📦 Qué incluye

- `config/kitty/` — mi configuración de Kitty para KDE (tema, opacidad, atajos).
- `config/kde/` — configs KDE **seguras/portables**: `kglobalshortcutsrc`, `kwinrc`, `kcminputrc`, `ksmserverrc`, `powermanagementprofilesrc`.
- `config/autostart/` — autostart de Waywallen.
- `local/bin/` — scripts del selector de fondos.
- `scripts/download-wallpapers.sh` — descarga mis wallpapers desde el Release.
- `packages/` — lista de mis programas instalados (referencia).

No se incluyen configs específicas de mi máquina (layouts de panel/monitores) ni secretos.

## 🚀 Instalación (recomendada)

```bash
git clone https://github.com/Lucifer516-sudoer/dotfiles-kde.git
cd dotfiles-kde
chmod +x install.sh
./install.sh
```

El instalador detecta tu distro (Fedora/Ubuntu/Arch), muestra una **ventana** (kdialog/zenity) con opciones **preseleccionadas**:

- **OBLIGATORIO (no se puede desmarcar):** selector de fondos + dependencias + atajo `Ctrl+Meta`.
- **Opcional (desmarcable):** Kitty + config, configs KDE seguras, Dolphin, zsh/starship/powerlevel10k, utilidades CLI, Brave, Spectacle, **descargar mis wallpapers**.

## 🖼️ Wallpapers

Mis wallpapers no van dentro del git (pesan). Se descargan desde el **Release** del repo:

```bash
./scripts/download-wallpapers.sh ~/Pictures/Wallpapers
```

## 🧩 Programas que uso (referencia)

Ver [`packages/apps-installed.md`](packages/apps-installed.md) y las listas exportadas en `packages/`.

## ⚠️ Notas

- Pensado para **KDE Plasma sobre Wayland/X11**.
- Revisa los scripts antes de ejecutarlos (buena práctica).
- Si usas Ubuntu/Fedora, asegúrate de tener `~/.local/bin` en el `PATH` (para `kde-material-you-colors` instalado por pip).

## Licencia

Uso personal. Toma lo que te sirva.
