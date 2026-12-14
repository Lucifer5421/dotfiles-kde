# Programas instalados (mi máquina)

> Lista exportada desde Arch Linux (`pacman -Qqe` y AUR). Úsala como referencia.
> **No necesitas instalar todo**: el instalador te deja elegir. El bloque del selector de fondos es obligatorio.

## Recomendados (KDE / uso diario)
| App | Para qué sirve |
|---|---|
| brave-bin | Navegador web (atajo: `Alt+R`) |
| kitty | Terminal GPU rápida (atajo: `Ctrl+Enter`) |
| dolphin | Gestor de archivos KDE (atajo: `Meta+E`) |
| spectacle | Capturas de pantalla de KDE |
| ark | Comprimir / descomprimir archivos |
| okular | Visor de PDF |
| gwenview / loupe | Visor de imágenes |
| vlc / mpv / showtime | Reproductores de video |
| elisa / decibels | Música / audio |
| kate / kwrite | Editor de texto KDE |
| partitionmanager | Gestión de particiones |
| filelight | Ver uso de disco |
| obs-studio | Grabar pantalla / streaming |
| kooha | Grabador de pantalla simple |
| qbittorrent | Cliente de torrents |
| onlyoffice-bin | Suite ofimática |
| upscayl-bin | Escalar/mejorar imágenes con IA |
| steam / lutris / heroic-games-launcher-bin | Juegos |
| fastfetch | Info del sistema en terminal |
| eza / bat / dust / lsd | Utilidades modernas de CLI |
| starship | Prompt bonito para la terminal |
| zsh + powerlevel10k | Shell + tema |

## Selector de fondos (OBLIGATORIO en el instalador)
| Componente | Para qué sirve |
|---|---|
| Waywallen (Flatpak `org.waywallen.waywallen`) | Gestor/selector de wallpapers |
| kde-material-you-colors | Aplica colores Material You al sistema según el fondo |
| ImageMagick (`convert`) | Procesa la imagen del fondo |
| sqlite3 | Lee la base de datos de Waywallen |
| qdbus / qdbus6 | Comunicación D-Bus con Plasma |
| python3 + PyGObject + GTK3 + gtk-layer-shell | Selector visual (panal) del script |
| flatpak | Necesario para Waywallen |

## Atajos de teclado
| Atajo | Acción |
|---|---|
| `Ctrl + Meta` | Abrir selector de fondos (Waywallen) y aplicar colores (script) |
| `Meta + E` | Abrir gestor de archivos (Dolphin) |
| `Ctrl + Enter` | Abrir Kitty |
| `Alt + R` | Abrir Brave |
| `Ctrl + Shift + X` | Abrir Glassy Music (si está instalado) |

## Listas completas
- `packages/pacman-explicit.txt` — paquetes explícitos (pacman)
- `packages/aur-explicit.txt` — paquetes AUR/local
