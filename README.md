# dotfiles-kde (KDE Plasma)

Mis configuraciones de **KDE Plasma** (portables para Fedora / Ubuntu / Arch) + un instalador con ventana para elegir qué instalar.

> El selector de fondos (Waywallen + colores Material You) es **obligatorio** en el instalador porque mis scripts lo necesitan. El resto es opcional (preseleccionado) y lo puedes desmarcar.

## 🎬 Demo

![Demo](assets/dotfile-demo.gif)

[▶ Ver video completo (mp4)](assets/dotfile.mp4) · [webm](assets/dotfile.webm)

## ⌨️ Atajos de teclado (globales KDE)

| Atajo | Acción |
|---|---|
| `Ctrl + Meta` | **Selector de fondos** (abre Waywallen y aplica colores Material You automáticamente) — *obligatorio* |
| `Ctrl + Enter` | Abrir **Kitty** (terminal) |
| `Meta + E` | **Gestor de archivos** (Dolphin) |
| `Ctrl + Shift + X` | Abrir **Glassy Music** (reproductor, opcional descargable) |
| `Alt + R` | Abrir **Brave** (opcional) |

> Los atajos globales se aplican con `kwriteconfig` y se recarga `kglobalaccel`. Si alguno no aparece, cierra sesión y vuelve a entrar.

### Atajos dentro de Kitty (mi config real)

| Atajo | Acción |
|---|---|
| `Ctrl + Shift + Enter` | Nueva ventana en la misma carpeta |
| `Ctrl + Shift + T` | Nueva pestaña en la misma carpeta |
| `Ctrl + D` | Cerrar terminal/sesión (EOF del shell, por defecto) |
| `Ctrl + Shift + Z` | Toggle layout stack (zoom del split) |
| `Ctrl + Shift + L` | Siguiente layout |
| `Ctrl + Shift + H` | Buscar en historial (scrollback) |
| `Ctrl + Shift + E` | Nueva ventana con vim |
| `Ctrl + Flechas` | Moverse entre ventanas/splits |
| `Ctrl + +/- / 0` | Zoom de fuente / reset |
| `F1/F2` | Copiar / pegar (buffer a) |
| `F3/F4` | Copiar / pegar (buffer b) |
| `Ctrl + Shift + P` luego `u` | Hints para abrir URLs |
| `Ctrl + Shift + P` luego `f` | Hints para rutas de archivos |
| `Ctrl + Shift + P` luego `l` | Hints para líneas |
| `Ctrl + Shift + P` luego `h` | Hints para hashes |
| `Ctrl + Shift + P` luego `w` | Hints para palabras |

## 🖼️ Selector de fondos (cómo funciona)

Scripts en `local/bin/`:

- `select_wallpaper.sh` — abre Waywallen y vigila el cambio de wallpaper; cuando cambias, aplica colores.
- `wallpaper_colors.sh` — lee el wallpaper seleccionado desde la DB de Waywallen y ejecuta `kde-material-you-colors` para generar el esquema Material You.
- `wallpaper_picker.py` / `wallpaper_picker.sh` / `wallpaper_picker_rofi.sh` — selector visual alternativo (panal / rofi).

**Dependencias (el instalador las instala):** `flatpak`, `org.waywallen.waywallen`, `kde-material-you-colors`, ImageMagick (`convert`), `sqlite3`, `qdbus`/`qt tools`, `python-gobject`, `gtk3`, `gtk-layer-shell`.

> Nota: Waywallen se instala por Flatpak (Flathub). En distros no-Arch, `kde-material-you-colors` puede instalarse vía `pip --user`.

> **VM / GPU sin renderer de Waywallen:** si el renderer de Waywallen no puede funcionar (VM, sin GPU/Vulkan usable), los scripts detectan la firma de fallo (`ww_bridge_pool_create failed`, `retained start failed`, `drm render-node query failed`, `drm_render_fd=-1`), crean el marcador `~/.cache/waywallen-renderer-broken`, y aplican el wallpaper seleccionado con el plugin nativo de Plasma `org.kde.image` (grupo de configuración `['Wallpaper','org.kde.image','General']`) en vez de forzar `org.waywallen.kde`. Así la selección se ve siempre en el escritorio, con los colores Material You aplicados igualmente.

## 📦 Qué incluye

- `config/kitty/` — mi configuración **completa** de Kitty (como mi máquina): `kitty.conf` + `kde.conf` + `rice.conf` + `session-config.sh` + `colors.conf` + `current-theme.conf` (YsDark, opacidad 0.65, fuente FantasqueSansM Nerd Font Mono 14, cursor/beam+trail, tabs powerline, scrollback, atajos, shell zsh).
- `config/zsh/` — mi configuración de terminal/shell: `.zshrc`, `.p10k.zsh`, `.zshenv` (powerlevel10k, aliases, plugins, fzf, funciones).
- `config/fastfetch/` — mi config de `fastfetch`.
- `config/kde/` — configs KDE portables:
  - **Seguras/base:** `kglobalshortcutsrc`, `kwinrc`, `kcminputrc`, `ksmserverrc`, `powermanagementprofilesrc`
  - **Layout (opcional):** `plasma-org.kde.plasma.desktop-appletsrc`, `plasmashellrc`, `plasmarc` (paneles/barras como mi máquina)
  - **Tema global/apariencia (opcional):** `kdeglobals`, `kwinrc` (Darkly), `kcminputrc` (cursor), `ksplashrc`, `plasmarc` (Ant-Dark), `gtk3-settings.ini`
- `config/autostart/` — autostart de Waywallen.
- `local/bin/` — scripts del selector de fondos.
- `scripts/download-wallpapers.sh` — descarga mis wallpapers desde el Release.
- `packages/` — lista de mis programas instalados (referencia).

> Nota: el layout de paneles/relojes y el tema global se aplican como **opciones** (preseleccionadas) porque dependen de temas/iconos/plasmoids instalados. Si falta algún tema/icono, Plasma usa el predeterminado.

## ⚡ Auto-installer (un solo comando, sin preguntas)

Instala **todo** con todas las dependencias, sin ventanas ni prompts (ideal para máquina nueva, SSH o VirtualBox):

```bash
curl -fsSL https://raw.githubusercontent.com/Lucifer5421/dotfiles-kde/main/bootstrap.sh | bash
```

Si `sudo` pide contraseña y no hay terminal interactiva (SSH / `guestcontrol` / pipe):

```bash
SUDO_PASS='tu_contraseña' bash -c 'curl -fsSL https://raw.githubusercontent.com/Lucifer5421/dotfiles-kde/main/bootstrap.sh | bash'
```

O, ya dentro del repo:

```bash
SUDO_PASS='tu_contraseña' ./autoinstall.sh     # equivale a ./install.sh --auto
./scripts/verify.sh                              # comprueba qué quedó OK / FAIL
```

**Qué resuelve el auto-installer automáticamente:**
- Arch: arranca `yay` desde su release binaria si no hay AUR helper, e instala por AUR `kwin-polonium-git`, `brave-bin`, `darkly-bin`, `zsh-theme-powerlevel10k`, `zsh-sudo`, `kde-material-you-colors`.
- Fedora / Ubuntu: repo oficial de Brave, Polonium como KWin script (`.kwinscript`) en `~/.local/share/kwin/scripts/polonium`, `kde-material-you-colors` vía pip.
- Común: `flatpak` + Flathub + Waywallen, `sqlite`, `ImageMagick`, `curl/unzip`, `qdbus`, `kde-material-you-colors`, Kitty, Dolphin, Spectacle, zsh/p10k/plugins, fastfetch/eza/bat/lsd/fzf, Glassy Music y los wallpapers del Release.
- Contraseña de `sudo`: variables `SUDO_PASS` (usa un helper temporal de askpass en `/tmp`, no guarda la contraseña en el repo).
- Opcional: `SKIP_COMPONENTS="brave,wallpapers" ./autoinstall.sh` para excluir algún bloque.

## 🚀 Instalación GUI (paso a paso, desde cero)

### 1) Clonar el repo

```bash
git clone https://github.com/Lucifer5421/dotfiles-kde.git
cd dotfiles-kde
```

### 2) Dar permisos y ejecutar el instalador

```bash
chmod +x install.sh scripts/download-wallpapers.sh
./install.sh
```

El instalador detecta tu distro (Fedora/Ubuntu/Arch) y muestra una **ventana** (kdialog/zenity) con opciones **ya preseleccionadas**:

- **OBLIGATORIO (no se puede desmarcar):** selector de fondos + dependencias + atajo `Ctrl+Meta`.
- **Opcional (preseleccionado, puedes desmarcar):**
  - Kitty + mi config completa (idéntica)
  - Layout de paneles/barras/relojes/widgets como mi máquina (incluye plasmoids como AndromedaLauncher/timestats)
  - Tema global/apariencia (Ant-Dark, Darkly, iconos Vivid-Glassy-Dark, cursor Arch, splash)
  - **Polonium (tiling KWin)** para que las ventanas NO se abran una encima de otra (mosaico, como mi máquina)
  - Configs KDE seguras (atajos/kwin/input/session)
  - Dolphin (`Meta+E`)
  - **Glassy Music** (NanKill, descarga desde GitHub, `Ctrl+Shift+X`)
  - Descargar mis wallpapers (Release)
  - zsh + powerlevel10k + plugins + **mi config completa de terminal** (.zshrc/.p10k.zsh/.zshenv/fastfetch), utilidades CLI, Brave, Spectacle

> Espera a que el instalador termine.

### 3) Después de que termine la instalación

- **Cierra sesión y vuelve a entrar** (para aplicar paneles, tema y atajos).
- Abre **Waywallen** una vez para que indexe tus wallpapers.
- Si instalaste la opción de **zsh** y quieres que sea tu shell por defecto:
  ```bash
  chsh -s "$(which zsh)"
  ```
  Luego cierra sesión y vuelve a entrar.

## 🖼️ Wallpapers

Mis wallpapers no van dentro del git (pesan). Se descargan desde el **Release** del repo.

**Opción A (recomendada):** marca la opción **“Descargar MIS wallpapers”** en el instalador (paso 2).

**Opción B (manual, si no los descargaste en el instalador):** ejecútalo después de que el instalador termine (o cuando quieras), desde dentro del repo:

```bash
cd ~/dotfiles-kde
./scripts/download-wallpapers.sh ~/Pictures/Wallpapers
```

Luego aplica un fondo con `Ctrl + Meta` (Waywallen).

## 🔄 Actualizar (solo si ya lo habías instalado antes)

Si ya clonaste el repo antes y quieres traer los cambios nuevos, haz esto (esto **no** reemplaza la instalación de la primera vez):

```bash
cd ~/dotfiles-kde
git pull
chmod +x install.sh scripts/download-wallpapers.sh
./install.sh
```

Después cierra sesión y vuelve a entrar.

## 🎵 Glassy Music (opcional, descargable)

El instalador puede descargar **Glassy Music (NanKill)** desde el release oficial de GitHub (`NanKillBro/glassy-music-nankill`), lo instala en `~/.local/share/glassy-music-nankill/` y crea el lanzador `~/.local/bin/glassy-music` + acceso de menú.

- Atajo: `Ctrl + Shift + X`

## 🎨 Tema global (opcional)

La opción “Tema global/apariencia” aplica mi apariencia de KDE (configs): Ant-Dark (plasma), Darkly (decoración/estilo), iconos Vivid-Glassy-Dark, cursor ArchCursorTheme, splash archsimpleblue, esquema MaterialYouDark base.

Para que se vea idéntico, en la máquina destino deben estar instalados esos temas/iconos/cursor/plasmoids (algunos no están en repos oficiales). Si falta alguno, Plasma usa el predeterminado sin romper nada.

## 🧩 Programas que uso (referencia)

Ver [`packages/apps-installed.md`](packages/apps-installed.md) y las listas exportadas en `packages/`.

## ⚠️ Notas / solución de problemas

- Pensado para **KDE Plasma sobre Wayland/X11**.
- **Cierra sesión y vuelve a entrar** después de instalar (para aplicar paneles, tema, atajos y tiling).
- **Ventanas una encima de otra:** instala/marca la opción **Polonium (tiling KWin)** y luego cierra sesión. (En Arch: `kwin-polonium-git`).
- **`Ctrl+Meta` no abre el selector:** verifica que existen `~/.local/bin/wallpaper_picker.sh` y `~/.local/share/applications/net.local.wallpaper_picker.sh.desktop`; si falta, vuelve a ejecutar `./install.sh` y re-login.
- **No se ven relojes/widgets del panel:** la opción “Layout paneles/barras/relojes/widgets” copia los plasmoids incluidos en `config/plasma/plasmoids/` a `~/.local/share/plasma/plasmoids/`. Requiere re-login.
- **No se ven wallpapers:** ejecuta `./scripts/download-wallpapers.sh ~/Pictures/Wallpapers` (o márcalo en el instalador) y abre Waywallen una vez para indexar.
- **Falta alguna dependencia/app:** el instalador y los scripts intentan detectar lo que falta y **te ofrecen instalarlo** (flatpak, Waywallen, sqlite, ImageMagick, kde-material-you-colors, curl/unzip, etc.). Necesitas internet y `sudo`.
- **Tema no idéntico al 100%:** el look depende de paquetes/temas (Darkly, iconos Vivid-Glassy-Dark, cursor Arch, etc.). El repo incluye Ant-Dark/splash/cursor/widgets; Darkly/iconos se instalan según disponibilidad de la distro.

## Licencia

Uso personal. Toma lo que te sirva.
