#!/usr/bin/env python3
"""system786 sol dok (Ubuntu üslubunda) — GTK3 + Wayland layer-shell.

Xüsusiyyətlər:
  * Ekranın solunda, ortada üzən şaquli dok (GtkLayerShell).
  * Tətbiqləri siçanla sürüşdürüb sırasını dəyişmək mümkündür; sıra
    ~/.config/system786/dock.conf faylında saxlanılır.
  * Hər tətbiqin yanındakı kiçik top vəziyyəti göstərir:
      yaşıl  — tətbiq açıqdır/işləyir
      boz    — tətbiq bağlıdır
      qırmızı — proses donub (T/t və ya yalnız D vəziyyəti)
      (zombie/çıxmış proseslər bağlı sayılır)
"""

from __future__ import annotations

import math
import os
import signal
import sys
from dataclasses import dataclass, field
from pathlib import Path

HERE = Path(__file__).resolve().parent
for candidate in (HERE, Path("/usr/local/lib/system786")):
    if (candidate / "system786_common.py").is_file():
        sys.path.insert(0, str(candidate))
        break

import gi  # noqa: E402

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk  # noqa: E402

try:
    gi.require_version("GtkLayerShell", "0.1")
    from gi.repository import GtkLayerShell  # noqa: E402
except (ValueError, ImportError):
    # Keep a usable floating dock even if the optional typelib is absent.
    GtkLayerShell = None

import system786_common as common  # noqa: E402

DOT_COLORS = {
    common.GREEN: (0.29, 0.87, 0.39),
    common.GRAY: (0.56, 0.56, 0.59),
    common.RED: (0.96, 0.27, 0.27),
}
STATUS_TEXT = {
    common.GREEN: "işləyir",
    common.GRAY: "bağlıdır",
    common.RED: "donub / cavab vermir",
}

CSS = b"""
#system786-dock-box {
    background-color: rgba(26, 26, 30, 0.82);
    border-radius: 20px;
    border: 1px solid rgba(255, 255, 255, 0.12);
    padding: 8px;
    box-shadow: 0 4px 18px rgba(0, 0, 0, 0.35);
}
.system786-dock-item {
    border-radius: 14px;
    background-color: transparent;
    padding: 4px;
    min-width: 48px;
    min-height: 44px;
}
.system786-dock-item:hover {
    background-color: rgba(255, 255, 255, 0.16);
}
.system786-dock-item.dragging {
    background-color: rgba(255, 255, 255, 0.22);
}
"""


def log(message: str) -> None:
    print(f"system786-dock: {message}", file=sys.stderr, flush=True)


def add_icon_search_paths() -> None:
    theme = Gtk.IconTheme.get_default()
    if theme is None:
        return
    data_home = os.environ.get("XDG_DATA_HOME") or str(Path.home() / ".local" / "share")
    roots = [
        Path("/var/lib/flatpak/exports/share/icons"),
        Path(data_home) / "flatpak" / "exports" / "share" / "icons",
        Path("/usr/local/share/icons"),
        Path("/usr/share/icons"),
        Path(data_home) / "icons",
    ]
    for root in roots:
        if root.is_dir():
            theme.append_search_path(str(root))


def load_icon_pixbuf(icon: str, size: int) -> GdkPixbuf.Pixbuf:
    theme = Gtk.IconTheme.get_default()
    pixbuf = None
    if icon and os.path.isabs(icon) and os.path.isfile(icon):
        try:
            pixbuf = GdkPixbuf.Pixbuf.new_from_file_at_scale(icon, size, size, True)
        except GLib.Error:
            pixbuf = None
    if pixbuf is None and theme is not None:
        for name in (icon or "application-x-executable", "application-x-executable"):
            try:
                pixbuf = theme.load_icon(name, size, Gtk.IconLookupFlags.FORCE_SIZE)
                break
            except GLib.Error:
                continue
    if pixbuf is None and theme is not None:
        try:
            pixbuf = theme.load_icon("image-missing", size, Gtk.IconLookupFlags.FORCE_SIZE)
        except GLib.Error:
            pixbuf = None
    if pixbuf is None:
        pixbuf = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, size, size)
        pixbuf.fill(0x80808080)
    width = pixbuf.get_width()
    height = pixbuf.get_height()
    if width != size or height != size:
        scale = min(size / max(width, 1), size / max(height, 1))
        new_w = max(1, int(round(width * scale)))
        new_h = max(1, int(round(height * scale)))
        pixbuf = pixbuf.scale_simple(new_w, new_h, GdkPixbuf.InterpType.BILINEAR)
    return pixbuf


@dataclass
class DockItem:
    spec: str
    resolved: common.ResolvedTarget | None
    name: str
    icon: str
    error: str | None = None
    status: str = common.GRAY
    pids: set[int] = field(default_factory=set)
    widget: Gtk.EventBox | None = None
    image: Gtk.Image | None = None
    dot: Gtk.DrawingArea | None = None


class System786Dock:
    def __init__(self) -> None:
        self.items: list[DockItem] = []
        self.drag_item: DockItem | None = None
        self.drag_start_index = 0
        self.drag_start_y = 0.0
        self.drag_moved = False
        self.dock_box: Gtk.EventBox | None = None
        self.window = Gtk.Window()
        self._build_window()
        self._load_items()
        GLib.timeout_add(1000, self._poll_status)

    def _build_window(self) -> None:
        self.window.set_title("system786 Dock")
        self.window.set_decorated(False)
        self.window.set_resizable(False)
        self.window.set_skip_taskbar_hint(True)
        self.window.set_skip_pager_hint(True)
        self.window.set_type_hint(Gdk.WindowTypeHint.DOCK)
        screen = self.window.get_screen()
        visual = screen.get_rgba_visual() if screen else None
        if visual is not None:
            self.window.set_visual(visual)
        self.window.set_app_paintable(True)

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(
            screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        add_icon_search_paths()

        if GtkLayerShell is not None:
            GtkLayerShell.init_for_window(self.window)
            GtkLayerShell.set_namespace(self.window, "system786-dock")
            GtkLayerShell.set_layer(self.window, GtkLayerShell.Layer.TOP)
            GtkLayerShell.set_anchor(self.window, GtkLayerShell.Edge.LEFT, True)
            GtkLayerShell.set_anchor(self.window, GtkLayerShell.Edge.TOP, True)
            GtkLayerShell.set_anchor(self.window, GtkLayerShell.Edge.BOTTOM, True)
            GtkLayerShell.set_keyboard_mode(self.window, GtkLayerShell.KeyboardMode.NONE)
            GtkLayerShell.set_margin(self.window, GtkLayerShell.Edge.LEFT, 8)
            GtkLayerShell.set_margin(self.window, GtkLayerShell.Edge.TOP, 8)
            GtkLayerShell.set_margin(self.window, GtkLayerShell.Edge.BOTTOM, 8)
            GtkLayerShell.set_exclusive_zone(self.window, 80)
        else:
            log("GtkLayerShell tapılmadı; adi pəncərə rejimində açılır")
            self.window.set_default_size(80, 480)

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.set_halign(Gtk.Align.START)
        outer.set_valign(Gtk.Align.FILL)
        self.dock_box = Gtk.EventBox()
        self.dock_box.set_name("system786-dock-box")
        self.dock_box.set_halign(Gtk.Align.CENTER)
        self.dock_box.set_valign(Gtk.Align.CENTER)
        self.dock_box.set_vexpand(True)
        self.dock_box.set_visible_window(True)
        self.box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.dock_box.add(self.box)
        outer.pack_start(self.dock_box, True, True, 0)
        self.window.add(outer)

    def _resolve(self, spec: str) -> tuple[common.ResolvedTarget | None, str, str, str | None]:
        try:
            resolved = common.resolve_target(spec)
            return resolved, resolved.name, resolved.icon, None
        except Exception as exc:  # noqa: BLE001
            log(f"{spec}: {exc}")
            filename = spec.split("%")[-1].rstrip("/").rsplit("/", 1)[-1]
            name = filename or spec
            return None, name, "application-x-executable", str(exc)

    def _load_items(self) -> None:
        specs = common.load_dock_targets()
        for spec in specs:
            resolved, name, icon, error = self._resolve(spec)
            item = DockItem(spec=spec, resolved=resolved, name=name, icon=icon, error=error)
            self.items.append(item)
            self._add_item_widget(item)
        self._update_all_tooltips()

    def _add_item_widget(self, item: DockItem) -> None:
        event_box = Gtk.EventBox()
        event_box.get_style_context().add_class("system786-dock-item")
        event_box.set_visible_window(True)
        event_box.set_can_focus(False)
        event_box.add_events(
            Gdk.EventMask.BUTTON_PRESS_MASK
            | Gdk.EventMask.BUTTON_RELEASE_MASK
            | Gdk.EventMask.POINTER_MOTION_MASK
            | Gdk.EventMask.ENTER_NOTIFY_MASK
            | Gdk.EventMask.LEAVE_NOTIFY_MASK
        )
        content = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=2)
        content.set_halign(Gtk.Align.CENTER)
        content.set_valign(Gtk.Align.CENTER)
        image = Gtk.Image.new_from_pixbuf(load_icon_pixbuf(item.icon, 36))
        image.set_size_request(36, 36)
        dot = Gtk.DrawingArea()
        dot.set_size_request(9, 9)
        dot.set_valign(Gtk.Align.CENTER)
        dot.connect("draw", self._draw_dot, item)
        content.pack_start(image, False, False, 0)
        content.pack_start(dot, False, False, 0)
        event_box.add(content)
        event_box.connect("button-press-event", self._on_button_press, item)
        event_box.connect("motion-notify-event", self._on_motion, item)
        event_box.connect("button-release-event", self._on_button_release, item)
        def _set_cursor(widget: Gtk.EventBox) -> None:
            display = Gdk.Display.get_default()
            window = widget.get_window()
            if display is not None and window is not None:
                window.set_cursor(Gdk.Cursor.new_from_name(display, "pointer"))

        event_box.connect("realize", _set_cursor)
        event_box.show_all()
        item.widget = event_box
        item.image = image
        item.dot = dot
        self.box.pack_start(event_box, False, False, 0)

    def _draw_dot(self, widget: Gtk.DrawingArea, cr, item: DockItem) -> bool:
        width = widget.get_allocated_width()
        height = widget.get_allocated_height()
        radius = 4.0
        red, green, blue = DOT_COLORS.get(item.status, DOT_COLORS[common.GRAY])
        cr.set_source_rgba(0.0, 0.0, 0.0, 0.35)
        cr.arc(width / 2 + 0.5, height / 2 + 0.5, radius + 0.8, 0, 2 * math.pi)
        cr.fill()
        cr.set_source_rgba(red, green, blue, 1.0)
        cr.arc(width / 2, height / 2, radius, 0, 2 * math.pi)
        cr.fill()
        return False

    def _update_all_tooltips(self) -> None:
        for item in self.items:
            if item.widget is None:
                continue
            status = STATUS_TEXT.get(item.status, item.status)
            if item.error:
                text = f"{item.name}\n{item.spec}\nxəta: {item.error}"
            else:
                text = f"{item.name}\n{item.spec}\n{status}"
            item.widget.set_tooltip_text(text)

    def _poll_status(self) -> bool:
        common.reap_children()
        processes = common.scan_processes()
        for item in self.items:
            item.pids = {pid for pid in item.pids if os.path.exists(f"/proc/{pid}")}
            tracked = item.pids or None
            status = common.app_status(item.resolved, processes, tracked)
            if status != item.status:
                item.status = status
                if item.dot is not None:
                    item.dot.queue_draw()
        self._update_all_tooltips()
        return True

    def _launch(self, item: DockItem) -> None:
        try:
            if item.resolved is None:
                item.resolved, item.name, item.icon, item.error = self._resolve(item.spec)
            if item.resolved is None:
                raise common.TargetError(item.error or "tətbiq tapılmadı")
            proc = common.launch_resolved(item.resolved)
            item.pids.add(proc.pid)
            item.error = None
        except Exception as exc:  # noqa: BLE001
            item.error = str(exc)
            log(f"{item.spec}: {exc}")
        self._update_all_tooltips()

    def _on_button_press(self, widget: Gtk.EventBox, event, item: DockItem) -> bool:
        if event.button == 3:
            self._show_context_menu(event, item)
            return True
        if event.button != 1:
            return False
        self.drag_item = item
        self.drag_start_index = self.items.index(item)
        self.drag_start_y = event.y_root
        self.drag_moved = False
        return True

    def _on_motion(self, widget: Gtk.EventBox, event, item: DockItem) -> bool:
        if self.drag_item is not item:
            return False
        if not (event.state & Gdk.ModifierType.BUTTON1_MASK):
            return False
        delta = event.y_root - self.drag_start_y
        if not self.drag_moved and abs(delta) < 6:
            return False
        self.drag_moved = True
        if widget.get_style_context() is not None:
            widget.get_style_context().add_class("dragging")
        slot = max(1, widget.get_allocated_height() + self.box.get_spacing())
        new_index = self.drag_start_index + int(round(delta / slot))
        new_index = max(0, min(len(self.items) - 1, new_index))
        current = self.items.index(item)
        if new_index != current:
            self.items.pop(current)
            self.items.insert(new_index, item)
            self.box.reorder_child(widget, new_index)
        return True

    def _on_button_release(self, widget: Gtk.EventBox, event, item: DockItem) -> bool:
        if event.button != 1 or self.drag_item is not item:
            return False
        moved = self.drag_moved
        style = widget.get_style_context()
        if style is not None:
            style.remove_class("dragging")
        self.drag_item = None
        self.drag_moved = False
        if moved:
            common.save_dock_targets([entry.spec for entry in self.items])
        else:
            self._launch(item)
        return True

    def _show_context_menu(self, event, item: DockItem) -> None:
        menu = Gtk.Menu()
        remove = Gtk.MenuItem(label="Dok-dan çıxar")
        remove.connect("activate", self._remove_item, item)
        menu.append(remove)
        menu.show_all()
        menu.attach_to_widget(item.widget, None)
        menu.popup_at_pointer(event)

    def _remove_item(self, _menu_item, item: DockItem) -> None:
        if item not in self.items:
            return
        self.items.remove(item)
        if item.widget is not None:
            self.box.remove(item.widget)
            item.widget.destroy()
        common.save_dock_targets([entry.spec for entry in self.items])

    def run(self) -> int:
        self._poll_status()
        self.window.show_all()
        self.window.connect("destroy", Gtk.main_quit)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGINT, self._quit)
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, self._quit)
        Gtk.main()
        return 0

    def _quit(self) -> bool:
        Gtk.main_quit()
        return False


def main() -> int:
    dock = System786Dock()
    return dock.run()


if __name__ == "__main__":
    raise SystemExit(main())
