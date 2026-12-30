#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Selector de fondos de Waywallen en panal compacto.

Tecnología: Python 3 + GTK3 + gtk-layer-shell + Cairo + GdkPixbuf.
No modifica la base de datos ni el daemon: solo consulta SQLite y aplica
mediante D-Bus, igual que el selector rofi de respaldo.
"""

import atexit
import glob
import logging
import math
import os
import re
import shlex
import shutil
import signal
import sqlite3
import subprocess
import sys
import tempfile
import time

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GdkPixbuf", "2.0")
gi.require_version("GtkLayerShell", "0.1")

from gi.repository import Gdk, GdkPixbuf, GLib, Gtk, GtkLayerShell  # noqa: E402
import cairo  # noqa: E402

HOME = os.path.expanduser("~")
DB_PATH = os.path.join(
    HOME, ".var/app/org.waywallen.waywallen/data/waywallen/waywallen-v2.db"
)
CACHE_HOME = os.environ.get("XDG_CACHE_HOME", os.path.join(HOME, ".cache"))
CACHE_DIR = os.path.join(CACHE_HOME, "wallpaper_thumbs", "hex")
PID_FILE = os.path.join(CACHE_HOME, "wallpaper_picker.pid")
LOG_FILE = os.path.join(CACHE_HOME, "wallpaper_picker.log")
COLORS_SCRIPT = os.path.join(HOME, ".local/bin/wallpaper_colors.sh")
CONFIG_PATH = os.path.join(
    HOME, ".var/app/org.waywallen.waywallen/config/waywallen/config.toml"
)


RENDERER_BROKEN_SIGNATURES = (
    "ww_bridge_pool_create failed",
    "retained start failed",
    "drm render-node query failed",
    "drm_render_fd=-1",
)


def _renderer_broken_marker_path():
    return os.path.join(
        os.environ.get("XDG_CACHE_HOME", os.path.join(HOME, ".cache")),
        "waywallen-renderer-broken",
    )


def mark_renderer_broken():
    """Marca de forma persistente que el renderer de Waywallen no funciona."""
    try:
        path = _renderer_broken_marker_path()
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("broken\n")
    except OSError:
        pass


def waywallen_renderer_broken():
    """True si el renderer Vulkan/DRM de Waywallen falló (VM / sin GPU)."""
    # Marcador manual/automatico (VM donde Waywallen no puede pintar aunque exista /dev/dri/renderD*).
    if os.path.isfile(_renderer_broken_marker_path()):
        return True
    log_path = os.path.join(
        os.environ.get("XDG_CACHE_HOME", os.path.join(HOME, ".cache")),
        "waywallen-selector.log",
    )
    try:
        with open(log_path, "r", errors="replace") as f:
            tail = f.read()[-20000:]
        if any(s in tail for s in RENDERER_BROKEN_SIGNATURES):
            mark_renderer_broken()
            return True
    except OSError:
        pass
    # También revisar el log del daemon de Waywallen.
    try:
        with open("/tmp/ww-daemon.log", "r", errors="replace") as f:
            tail = f.read()[-20000:]
        if any(s in tail for s in RENDERER_BROKEN_SIGNATURES):
            mark_renderer_broken()
            return True
    except OSError:
        pass
    # Sin nodo de render DRM no hay renderer Vulkan usable.
    if not glob.glob("/dev/dri/renderD*"):
        mark_renderer_broken()
        return True
    return False


def ensure_waywallen_plugin():
    """Restaura el plugin de Plasma si un reinicio del daemon lo dejó en org.kde.image.

    Sin esto, ApplyById cambia el ID en el daemon pero el escritorio sigue
    mostrando el fondo estático previo, que es exactamente el síntoma
    "selecciono imagen y no cambia". Si el renderer de Waywallen no funciona,
    NO se restaura: el fallback de wallpaper_colors.sh aplica org.kde.image.
    """
    if waywallen_renderer_broken():
        return False
    qdbus = shutil.which("qdbus6") or shutil.which("qdbus")
    if not qdbus:
        logging.warning("No hay qdbus; no se puede verificar el plugin de Plasma")
        return False

    script = """
var ds = desktops();
for (var i = 0; i < ds.length; i++) {
    if (ds[i].wallpaperPlugin !== "org.waywallen.kde") {
        ds[i].wallpaperPlugin = "org.waywallen.kde";
        print("restaurado screen=" + ds[i].screen);
    }
}
"""
    try:
        result = subprocess.run(
            [
                qdbus,
                "org.kde.plasmashell",
                "/PlasmaShell",
                "org.kde.PlasmaShell.evaluateScript",
                script,
            ],
            capture_output=True,
            text=True,
            timeout=8,
        )
    except Exception:
        logging.exception("Error al verificar el plugin de Plasma")
        return False

    if result.returncode != 0:
        logging.error(
            "qdbus falló rc=%s stdout=%r stderr=%r",
            result.returncode,
            result.stdout,
            result.stderr,
        )
        return False

    changed = result.stdout.strip()
    if changed:
        logging.info("Plugin de Plasma: %s", changed.replace("\n", "; "))
    return True


# ---------------------------------------------------------------------------
# Geometría del panal
# ---------------------------------------------------------------------------
# Hexágonos de punta arriba. W es la separación horizontal exacta del panal.
R = 68.0                       # radio de referencia
W = math.sqrt(3.0) * R         # ancho de un hexágono
ROW_STEP = 1.90 * R            # separación vertical entre filas
COLS = 8
ROWS = 3
PAGE_SIZE = COLS * ROWS        # 24 fondos por bloque
ARC = 68.0                     # profundidad de la sonrisa
PAD = 22.0                     # margen interno de la ventana
GAP = 0.88                     # hexágono dibujado algo más pequeño que R
DRAW_R = R * GAP

# Colores
NEUTRAL_TOP = (0.20, 0.22, 0.26)
NEUTRAL_BOTTOM = (0.09, 0.11, 0.14)
BORDER_RGBA = (1.0, 1.0, 1.0, 0.55)
BORDER_HOVER_RGBA = (1.0, 1.0, 1.0, 0.88)
ACCENT = (1.0, 0.62, 0.36)     # naranja cálido para la selección
ERROR = (1.0, 0.25, 0.25)

IMAGE_EXTS = {
    ".jpg", ".jpeg", ".png", ".webp", ".bmp", ".gif", ".jxl", ".avif", ".tif",
    ".tiff",
}
VIDEO_EXTS = {".mp4", ".webm", ".mkv", ".mov", ".avi", ".m4v", ".wmv", ".flv"}

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s %(levelname)s %(message)s",
    stream=sys.stderr,
)


def log_exception(exc_type, exc_value, exc_tb):
    logging.error("Excepción no controlada", exc_info=(exc_type, exc_value, exc_tb))


sys.excepthook = log_exception


def translate_portal(path):
    """Traduce rutas del portal de Flatpak a la ruta real de $HOME."""
    if not path:
        return path
    return re.sub(
        r"/run/user/\d+/doc/[^/]+/fondos", os.path.join(HOME, "fondos"), path
    )


def join_path(base, rel):
    if not rel:
        return ""
    if os.path.isabs(rel):
        return translate_portal(rel)
    return translate_portal(os.path.join(base or "", rel))


def load_items():
    """Lee la biblioteca visible. Es rápida: solo 4 columnas y 392 filas."""
    started = time.monotonic()
    uri = "file:{}?mode=ro".format(DB_PATH)
    con = sqlite3.connect(uri, uri=True)
    con.row_factory = sqlite3.Row
    try:
        rows = con.execute(
            """
            SELECT i.id, i.display_name, i.type, i.path, i.preview_path,
                   l.path AS library_path
            FROM item i
            JOIN library l ON i.library_id = l.id
            WHERE i.hidden = 0
            ORDER BY i.id
            """
        ).fetchall()
    finally:
        con.close()

    items = []
    for row in rows:
        library = translate_portal(row["library_path"] or "")
        path = join_path(library, row["path"] or "")
        preview = join_path(library, row["preview_path"] or "")
        items.append(
            {
                "id": int(row["id"]),
                "name": row["display_name"] or os.path.basename(path),
                "type": row["type"] or "",
                "path": path,
                "preview": preview,
            }
        )
    logging.info(
        "Biblioteca cargada: %d elementos en %.1f ms",
        len(items),
        (time.monotonic() - started) * 1000.0,
    )
    return items


def find_source(item):
    """Devuelve el archivo del que se puede sacar la miniatura."""
    preview = item.get("preview") or ""
    if preview and os.path.isfile(preview):
        return preview

    path = item.get("path") or ""
    if path and os.path.isdir(path):
        for pattern in ("preview.*", "Preview.*", "PREVIEW.*"):
            for candidate in sorted(glob.glob(os.path.join(path, pattern))):
                if os.path.isfile(candidate):
                    return candidate

    if path and os.path.isfile(path):
        ext = os.path.splitext(path)[1].lower()
        if ext in IMAGE_EXTS or ext in VIDEO_EXTS:
            return path

    if path:
        directory = os.path.dirname(path)
        if directory and os.path.isdir(directory):
            for candidate in sorted(glob.glob(os.path.join(directory, "preview.*"))):
                if os.path.isfile(candidate):
                    return candidate
    return None


def thumbnail_cache_path(item):
    return os.path.join(CACHE_DIR, "{}.jpg".format(item["id"]))


def make_thumbnail(item):
    """Genera y cachea un cuadrado de 256x256 recortado desde la miniatura."""
    source = find_source(item)
    if not source:
        return None

    cache = thumbnail_cache_path(item)
    try:
        source_mtime = os.path.getmtime(source)
        if os.path.isfile(cache) and os.path.getmtime(cache) >= source_mtime:
            return cache
    except OSError:
        pass

    os.makedirs(CACHE_DIR, exist_ok=True)
    load_source = source
    temp_video = None

    ext = os.path.splitext(source)[1].lower()
    if ext in VIDEO_EXTS:
        temp_video = tempfile.NamedTemporaryFile(
            prefix="wallpaper_hex_", suffix=".png", delete=False
        )
        temp_video.close()
        extracted = False
        for seek in ("1", "0"):
            result = subprocess.run(
                [
                    "ffmpeg", "-loglevel", "error", "-ss", seek,
                    "-i", source, "-frames:v", "1", "-y", temp_video.name,
                ],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                timeout=25,
            )
            if result.returncode == 0 and os.path.getsize(temp_video.name) > 0:
                extracted = True
                break
        if not extracted:
            logging.warning("No se pudo extraer fotograma de vídeo: %s", source)
            return None
        load_source = temp_video.name

    temp_cache = cache + ".tmp"
    try:
        info = GdkPixbuf.Pixbuf.get_file_info(load_source)
        if info is None:
            logging.warning("Formato de imagen no soportado: %s", load_source)
            return None
        _fmt, width, height = info
        if width <= 0 or height <= 0:
            return None

        target = 256
        if width >= height:
            new_w = target
            new_h = max(1, int(round(target * height / width)))
        else:
            new_h = target
            new_w = max(1, int(round(target * width / height)))

        pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(
            load_source, new_w, new_h, True
        )
        side = min(pixbuf.get_width(), pixbuf.get_height())
        x = (pixbuf.get_width() - side) // 2
        y = (pixbuf.get_height() - side) // 2
        square = pixbuf.new_subpixbuf(x, y, side, side)
        square = square.scale_simple(
            target, target, GdkPixbuf.InterpType.BILINEAR
        )
        square.savev(temp_cache, "jpeg", ["quality"], ["88"])
        os.replace(temp_cache, cache)
        return cache
    except Exception:
        logging.exception("Error generando miniatura de %s", item.get("id"))
        try:
            if os.path.exists(temp_cache):
                os.unlink(temp_cache)
        except OSError:
            pass
        return None
    finally:
        if temp_video is not None:
            try:
                os.unlink(temp_video.name)
            except OSError:
                pass


def load_surface(path):
    """Carga un JPEG cacheado y lo convierte en superficie Cairo."""
    pixbuf = GdkPixbuf.Pixbuf.new_from_file(path)
    surface = Gdk.cairo_surface_create_from_pixbuf(pixbuf, 1, None)
    return pixbuf, surface


def hex_points(cx, cy, radius):
    points = []
    for index in range(6):
        angle = math.radians(60.0 * index - 90.0)
        points.append(
            (cx + radius * math.cos(angle), cy + radius * math.sin(angle))
        )
    return points


def hex_path(cr, cx, cy, radius):
    points = hex_points(cx, cy, radius)
    cr.move_to(*points[0])
    for point in points[1:]:
        cr.line_to(*point)
    cr.close_path()


def point_in_hex(px, py, cx, cy, radius):
    points = hex_points(cx, cy, radius)
    inside = False
    j = len(points) - 1
    for i in range(len(points)):
        xi, yi = points[i]
        xj, yj = points[j]
        if ((yi > py) != (yj > py)) and (
            px < (xj - xi) * (py - yi) / (yj - yi) + xi
        ):
            inside = not inside
        j = i
    return inside


class WallpaperPicker:
    def __init__(self):
        self.items = load_items()
        if not self.items:
            logging.error("La biblioteca está vacía; no hay nada que mostrar.")
            sys.exit(1)

        self.index = self.current_wallpaper_index()
        self.page_start = 0
        self.hovered = -1
        self.surfaces = {}
        self.failed = set()
        self.pending = []
        self.load_generation = 0
        self.error_until = 0.0
        self.closed = False
        self.draw_count = 0

        self.centers, self.win_w, self.win_h = self.compute_layout()

        self.window = Gtk.Window()
        self.window.set_title("Selector de fondos")
        self.window.set_decorated(False)
        self.window.set_resizable(False)
        self.window.set_skip_taskbar_hint(True)
        self.window.set_skip_pager_hint(True)
        self.window.set_keep_above(True)
        self.window.set_accept_focus(True)
        self.window.set_focus_on_map(True)
        self.window.set_can_focus(True)
        self.window.set_default_size(self.win_w, self.win_h)
        self.window.set_size_request(self.win_w, self.win_h)
        self.window.set_app_paintable(True)

        screen = self.window.get_screen()
        visual = screen.get_rgba_visual()
        if visual is not None and screen.is_composited():
            self.window.set_visual(visual)

        self.canvas = Gtk.DrawingArea()
        self.canvas.set_size_request(self.win_w, self.win_h)
        self.canvas.set_app_paintable(True)
        self.canvas.set_can_focus(False)
        self.window.add(self.canvas)

        self.setup_layer_shell()
        self.setup_events()
        self.reload_page(force=True)

        self.canvas.connect("draw", self.on_draw)
        self.canvas.connect("button-press-event", self.on_button_press)
        self.canvas.connect("motion-notify-event", self.on_motion)
        self.canvas.connect("leave-notify-event", self.on_leave)
        self.canvas.connect("scroll-event", self.on_scroll)
        self.window.connect("realize", self.on_realize)
        self.window.connect("map-event", self.on_map)
        self.window.connect("key-press-event", self.on_key_press)

        self.window.show_all()
        logging.info(
            "Índice inicial: %d (id=%s)",
            self.index,
            self.items[self.index]["id"] if self.items else "?",
        )

    def current_wallpaper_index(self):
        """Empieza en el fondo que Waywallen tiene aplicado ahora mismo."""
        try:
            with open(CONFIG_PATH, "r", encoding="utf-8") as handle:
                config = handle.read()
        except OSError:
            return 0

        match = re.search(
            r"^\s*last_wallpaper\s*=\s*[\"']?(\d+)", config, re.MULTILINE
        )
        if match is None:
            return 0

        wallpaper_id = int(match.group(1))
        for index, item in enumerate(self.items):
            if item["id"] == wallpaper_id:
                return index
        logging.warning(
            "El fondo actual id=%s no está en la biblioteca visible", wallpaper_id
        )
        return 0

    # ------------------------------------------------------------------
    # Ventana / layer-shell
    # ------------------------------------------------------------------
    def compute_layout(self):
        raw = []
        for row in range(ROWS):
            for col in range(COLS):
                x = col * W + (row % 2) * (W / 2.0)
                y = row * ROW_STEP
                raw.append((x, y))

        min_x = min(x - W / 2.0 for x, _y in raw)
        max_x = max(x + W / 2.0 for x, _y in raw)
        min_y = min(y - R for _x, y in raw)
        max_y = max(y + R for _x, y in raw)
        center_x = (min_x + max_x) / 2.0
        half_span = max(1.0, (max_x - min_x) / 2.0)

        curved = []
        for x, y in raw:
            t = (x - center_x) / half_span
            # Sonrisa: centro más bajo que los extremos.
            y += ARC * (1.0 - t * t)
            curved.append((x, y))

        min_x = min(x - W / 2.0 for x, _y in curved)
        max_x = max(x + W / 2.0 for x, _y in curved)
        min_y = min(y - R for _x, y in curved)
        max_y = max(y + R for _x, y in curved)

        offset_x = -min_x + PAD
        offset_y = -min_y + PAD
        centers = [(x + offset_x, y + offset_y) for x, y in curved]
        width = int(math.ceil(max_x - min_x + 2.0 * PAD))
        height = int(math.ceil(max_y - min_y + 2.0 * PAD))
        return centers, width, height

    def setup_layer_shell(self):
        GtkLayerShell.init_for_window(self.window)
        GtkLayerShell.set_namespace(self.window, "wallpaper-picker")
        GtkLayerShell.set_layer(self.window, GtkLayerShell.Layer.OVERLAY)
        # EXCLUSIVE garantiza que las flechas/Enter/Esc lleguen al selector.
        # El ratón sigue limitado a los hexágonos por la input region.
        GtkLayerShell.set_keyboard_mode(
            self.window, GtkLayerShell.KeyboardMode.EXCLUSIVE
        )
        GtkLayerShell.set_exclusive_zone(self.window, 0)

        display = Gdk.Display.get_default()
        monitor = display.get_primary_monitor() if display else None
        if monitor is None and display is not None:
            monitor = display.get_monitor(0)
        if monitor is not None:
            GtkLayerShell.set_monitor(self.window, monitor)
            geometry = monitor.get_geometry()
            left = max(0, (geometry.width - self.win_w) // 2)
        else:
            left = max(0, (1920 - self.win_w) // 2)

        GtkLayerShell.set_anchor(self.window, GtkLayerShell.Edge.TOP, True)
        GtkLayerShell.set_anchor(self.window, GtkLayerShell.Edge.LEFT, True)
        GtkLayerShell.set_margin(self.window, GtkLayerShell.Edge.TOP, 8)
        GtkLayerShell.set_margin(self.window, GtkLayerShell.Edge.LEFT, left)

    def setup_events(self):
        self.canvas.add_events(
            Gdk.EventMask.POINTER_MOTION_MASK
            | Gdk.EventMask.BUTTON_PRESS_MASK
            | Gdk.EventMask.SCROLL_MASK
            | Gdk.EventMask.SMOOTH_SCROLL_MASK
            | Gdk.EventMask.LEAVE_NOTIFY_MASK
        )

    def on_realize(self, *_args):
        gdk_window = self.window.get_window()
        logging.info(
            "Ventana lista: %sx%s",
            gdk_window.get_width() if gdk_window else -1,
            gdk_window.get_height() if gdk_window else -1,
        )
        self.update_input_region()

    def on_map(self, *_args):
        GLib.timeout_add(80, self.grab_keyboard_focus)
        GLib.timeout_add(250, self.update_input_region)

    def grab_keyboard_focus(self):
        self.window.grab_focus()
        return False

    def update_input_region(self):
        """Solo los hexágonos reciben clics; el resto deja pasar el ratón."""
        gdk_window = self.window.get_window()
        if gdk_window is None:
            return
        region = cairo.Region()
        for slot, (cx, cy) in enumerate(self.centers):
            item_index = self.page_start + slot
            if item_index >= len(self.items):
                continue
            radius = DRAW_R * 1.18
            box_w = math.sqrt(3.0) * radius
            box_h = 2.0 * radius
            region.union(
                cairo.RectangleInt(
                    int(round(cx - box_w / 2.0)),
                    int(round(cy - box_h / 2.0)),
                    int(round(box_w)),
                    int(round(box_h)),
                )
            )
        gdk_window.input_shape_combine_region(region, 0, 0)

    # ------------------------------------------------------------------
    # Página / miniaturas
    # ------------------------------------------------------------------
    def page_start_for_index(self):
        # Bloques de 24 sin solaparse. La última página puede tener menos.
        return (self.index // PAGE_SIZE) * PAGE_SIZE

    def reload_page(self, force=False):
        new_start = self.page_start_for_index()
        if not force and new_start == self.page_start and self.surfaces:
            return
        self.page_start = new_start
        self.load_generation += 1
        generation = self.load_generation

        page_items = self.items[self.page_start:self.page_start + PAGE_SIZE]
        page_ids = {item["id"] for item in page_items}
        self.surfaces = {
            item_id: value
            for item_id, value in self.surfaces.items()
            if item_id in page_ids
        }
        self.pending = []

        for item in page_items:
            item_id = item["id"]
            if item_id in self.surfaces or item_id in self.failed:
                continue
            cache = thumbnail_cache_path(item)
            if os.path.isfile(cache):
                try:
                    self.surfaces[item_id] = load_surface(cache)
                    continue
                except Exception:
                    logging.exception("Caché ilegible, se regenerará: %s", cache)
                    try:
                        os.unlink(cache)
                    except OSError:
                        pass
            self.pending.append(item)

        if hasattr(self, "window"):
            self.canvas.queue_draw()
            self.update_input_region()
        if self.pending:
            GLib.idle_add(self.load_next_thumbnail, generation)

    def load_next_thumbnail(self, generation):
        if generation != self.load_generation or not self.pending:
            return False
        item = self.pending.pop(0)
        try:
            cache = make_thumbnail(item)
            if cache:
                self.surfaces[item["id"]] = load_surface(cache)
                self.canvas.queue_draw()
            else:
                self.failed.add(item["id"])
        except Exception:
            logging.exception("Miniatura fallida id=%s", item.get("id"))
            self.failed.add(item["id"])
        if self.pending:
            GLib.timeout_add(12, self.load_next_thumbnail, generation)
        return False

    # ------------------------------------------------------------------
    # Dibujo
    # ------------------------------------------------------------------
    def on_draw(self, _widget, cr):
        self.draw_count += 1
        if self.draw_count == 1:
            logging.info(
                "Primer dibujo: %sx%s",
                self.canvas.get_allocated_width(),
                self.canvas.get_allocated_height(),
            )
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.0)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)

        visible = []
        for slot, (cx, cy) in enumerate(self.centers):
            item_index = self.page_start + slot
            if item_index >= len(self.items):
                continue
            visible.append((item_index, cx, cy))

        # Los no seleccionados primero, el seleccionado al final para que
        # su borde luminoso quede por encima de los vecinos.
        for item_index, cx, cy in visible:
            if item_index != self.index:
                self.draw_hex(cr, cx, cy, item_index, selected=False)
        for item_index, cx, cy in visible:
            if item_index == self.index:
                self.draw_hex(cr, cx, cy, item_index, selected=True)
        return False

    def draw_hex(self, cr, cx, cy, item_index, selected):
        item = self.items[item_index]
        radius = DRAW_R * (1.10 if selected else 1.0)
        hovered = item_index == self.hovered

        # Sombra suave para que flote, sin banda de fondo.
        cr.save()
        hex_path(cr, cx, cy + 2.5, radius + 2.0)
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.34)
        cr.fill()
        cr.restore()

        # Imagen recortada al hexágono.
        cr.save()
        hex_path(cr, cx, cy, radius)
        cr.clip()

        gradient = cairo.LinearGradient(cx, cy - radius, cx, cy + radius)
        gradient.add_color_stop_rgb(0.0, *NEUTRAL_TOP)
        gradient.add_color_stop_rgb(1.0, *NEUTRAL_BOTTOM)
        cr.set_source(gradient)
        cr.paint()

        loaded = self.surfaces.get(item["id"])
        if loaded is not None:
            _pixbuf, surface = loaded
            surface_w = max(1, surface.get_width())
            surface_h = max(1, surface.get_height())
            cr.save()
            cr.translate(cx - radius, cy - radius)
            cr.scale((2.0 * radius) / surface_w, (2.0 * radius) / surface_h)
            cr.set_source_surface(surface, 0.0, 0.0)
            cr.paint()
            cr.restore()
        cr.restore()

        # Borde fino y resplandor de selección.
        cr.save()
        hex_path(cr, cx, cy, radius)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        if selected:
            error_active = time.monotonic() < self.error_until
            color = ERROR if error_active else ACCENT
            cr.set_source_rgba(color[0], color[1], color[2], 0.16)
            cr.set_line_width(9.0)
            cr.stroke_preserve()
            cr.set_source_rgba(color[0], color[1], color[2], 0.34)
            cr.set_line_width(5.0)
            cr.stroke_preserve()
            cr.set_source_rgba(
                min(1.0, color[0] + 0.18),
                min(1.0, color[1] + 0.18),
                min(1.0, color[2] + 0.18),
                0.96,
            )
            cr.set_line_width(2.2)
            cr.stroke()
        else:
            rgba = BORDER_HOVER_RGBA if hovered else BORDER_RGBA
            cr.set_source_rgba(*rgba)
            cr.set_line_width(1.7 if hovered else 1.5)
            cr.stroke()
        cr.restore()

    # ------------------------------------------------------------------
    # Navegación / acciones
    # ------------------------------------------------------------------
    def set_index(self, new_index):
        if not self.items:
            return
        new_index = max(0, min(len(self.items) - 1, new_index))
        if new_index == self.index:
            return
        old_start = self.page_start
        self.index = new_index
        new_start = self.page_start_for_index()
        if new_start != old_start:
            self.reload_page()
        self.canvas.queue_draw()

    def move_horizontal(self, delta):
        """Se mueve dentro de la fila; al llegar al extremo salta de bloque."""
        if not self.items:
            return
        page_start = self.page_start
        slot = self.index - page_start
        row, col = divmod(slot, COLS)

        if delta > 0:
            if col < COLS - 1:
                target = self.index + 1
                if target < len(self.items) and (target - page_start) // COLS == row:
                    self.set_index(target)
                    return
            next_start = page_start + PAGE_SIZE
            if next_start < len(self.items):
                target = next_start + row * COLS
                if target >= len(self.items):
                    target = len(self.items) - 1
                self.set_index(target)
        else:
            if col > 0:
                target = self.index - 1
                if target >= 0 and (target - page_start) // COLS == row:
                    self.set_index(target)
                    return
            prev_start = page_start - PAGE_SIZE
            if prev_start >= 0:
                target = prev_start + row * COLS + (COLS - 1)
                if target >= len(self.items):
                    target = len(self.items) - 1
                self.set_index(target)

    def move_vertical(self, delta):
        """Sube/baja de fila; si se sale del bloque, pasa al bloque vecino."""
        if not self.items:
            return
        page_start = self.page_start
        slot = self.index - page_start
        row, col = divmod(slot, COLS)
        new_row = row + delta

        if 0 <= new_row < ROWS:
            target = page_start + new_row * COLS + col
            if target < len(self.items) and (target - page_start) // COLS == new_row:
                self.set_index(target)
                return

        new_start = page_start + (PAGE_SIZE if delta > 0 else -PAGE_SIZE)
        if 0 <= new_start < len(self.items):
            target_row = 0 if delta > 0 else ROWS - 1
            target = new_start + target_row * COLS + col
            if target >= len(self.items):
                target = len(self.items) - 1
            self.set_index(target)

    def move_page(self, delta):
        if not self.items:
            return
        target = self.index + delta * PAGE_SIZE
        target = max(0, min(len(self.items) - 1, target))
        self.set_index(target)

    def on_key_press(self, _widget, event):
        key = event.keyval
        if key == Gdk.KEY_Escape:
            self.close()
            return True
        if key in (Gdk.KEY_Return, Gdk.KEY_KP_Enter):
            self.apply_selected()
            return True
        if key == Gdk.KEY_Left:
            self.move_horizontal(-1)
            return True
        if key == Gdk.KEY_Right:
            self.move_horizontal(1)
            return True
        if key == Gdk.KEY_Up:
            self.move_vertical(-1)
            return True
        if key == Gdk.KEY_Down:
            self.move_vertical(1)
            return True
        if key == Gdk.KEY_Page_Up:
            self.move_page(-1)
            return True
        if key == Gdk.KEY_Page_Down:
            self.move_page(1)
            return True
        if key == Gdk.KEY_Home:
            self.set_index(0)
            return True
        if key == Gdk.KEY_End:
            self.set_index(len(self.items) - 1)
            return True
        return False

    def hit_test(self, px, py):
        for slot, (cx, cy) in enumerate(self.centers):
            item_index = self.page_start + slot
            if item_index >= len(self.items):
                continue
            if point_in_hex(px, py, cx, cy, DRAW_R * 1.20):
                return item_index
        return None

    def on_button_press(self, _widget, event):
        if event.button == 3:
            self.close()
            return True
        if event.button != 1:
            return False
        item_index = self.hit_test(event.x, event.y)
        if item_index is None:
            return False
        if item_index == self.index:
            self.apply_selected()
        else:
            self.set_index(item_index)
        return True

    def on_motion(self, _widget, event):
        item_index = self.hit_test(event.x, event.y)
        if item_index != self.hovered:
            self.hovered = -1 if item_index is None else item_index
            self.canvas.queue_draw()
        return False

    def on_leave(self, *_args):
        if self.hovered != -1:
            self.hovered = -1
            self.canvas.queue_draw()
        return False

    def on_scroll(self, _widget, event):
        page = bool(event.state & Gdk.ModifierType.SHIFT_MASK)
        if event.direction == Gdk.ScrollDirection.UP:
            if page:
                self.move_page(-1)
            else:
                self.move_horizontal(-1)
            return True
        if event.direction == Gdk.ScrollDirection.DOWN:
            if page:
                self.move_page(1)
            else:
                self.move_horizontal(1)
            return True
        return False

    def apply_selected(self):
        if not self.items:
            return
        item = self.items[self.index]
        item_id = str(item["id"])
        logging.info("Aplicando id=%s nombre=%s", item_id, item["name"])
        command = [
            "busctl", "--user", "call",
            "org.waywallen.waywallen.Daemon",
            "/org/waywallen/waywallen/Daemon",
            "org.waywallen.waywallen.Daemon1",
            "ApplyById", "s", item_id,
        ]
        try:
            result = subprocess.run(
                command, capture_output=True, text=True, timeout=15
            )
        except Exception:
            logging.exception("Error ejecutando busctl")
            self.flash_error()
            return

        if result.returncode != 0:
            # Sin renderer Vulkan/DRM (p. ej. VirtualBox), ApplyById falla,
            # pero el fallback de wallpaper_colors.sh aplica la imagen
            # directamente en Plasma: no abortar la selección.
            logging.warning(
                "ApplyById falló (rc=%s); aplicando fallback directo: %s",
                result.returncode, result.stderr.strip(),
            )
            # Si el fallo es del renderer (firma en la salida), marcar el
            # modo fallback para el resto de la maquina (org.kde.image).
            blob = (result.stderr or "") + (result.stdout or "")
            if any(sig in blob for sig in RENDERER_BROKEN_SIGNATURES):
                mark_renderer_broken()
                logging.info(
                    "Renderer de Waywallen roto detectado; marcado marker"
                )
        else:
            logging.info("busctl OK: %s", result.stdout.strip())
            # Si el daemon se reinició, Plasma puede haber vuelto al fondo estático
            # (org.kde.image). Restaurar el plugin aquí evita que el ID cambiado no
            # se vea en el escritorio.
            ensure_waywallen_plugin()
        # Los colores se aplican un segundo después, como en el rofi original.
        shell_command = (
            "sleep 1; exec {} {} >>{} 2>&1"
        ).format(
            shlex.quote(COLORS_SCRIPT),
            shlex.quote(item_id),
            shlex.quote(LOG_FILE),
        )
        try:
            subprocess.Popen(
                ["bash", "-c", shell_command],
                start_new_session=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
        except Exception:
            logging.exception("No se pudo lanzar wallpaper_colors.sh")
        self.close()

    def flash_error(self):
        self.error_until = time.monotonic() + 1.5
        self.canvas.queue_draw()
        GLib.timeout_add(1600, self.clear_error)

    def clear_error(self):
        self.error_until = 0.0
        self.canvas.queue_draw()
        return False

    def close(self):
        if self.closed:
            return
        self.closed = True
        logging.info("Cerrando selector")
        Gtk.main_quit()


def write_pid_file():
    try:
        os.makedirs(os.path.dirname(PID_FILE), exist_ok=True)
        with open(PID_FILE, "w", encoding="utf-8") as handle:
            handle.write(str(os.getpid()))
    except OSError:
        logging.exception("No se pudo escribir el pidfile")


def remove_pid_file():
    try:
        if os.path.exists(PID_FILE):
            with open(PID_FILE, "r", encoding="utf-8") as handle:
                pid = handle.read().strip()
            if pid == str(os.getpid()):
                os.unlink(PID_FILE)
    except OSError:
        pass


def main():
    logging.info("Iniciando selector de fondos")
    write_pid_file()
    atexit.register(remove_pid_file)

    def quit_handler(*_args):
        Gtk.main_quit()
        return False

    signal.signal(signal.SIGTERM, quit_handler)
    signal.signal(signal.SIGINT, quit_handler)

    try:
        picker = WallpaperPicker()
        Gtk.main()
        del picker
    except Exception:
        logging.exception("Fallo fatal del selector")
        return 1
    finally:
        remove_pid_file()
    return 0


if __name__ == "__main__":
    sys.exit(main())
