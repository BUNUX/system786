#!/usr/bin/env python3
"""system786 Qısa Yollar — qlobal qısa yollar üçün GTK3 tənzimləmə pəncərəsi.

Fayl: ~/.config/system786/shortcuts.conf
Format (limitsiz sayda sətir):
    ctrl, i, o = apt%firefox
    super, f = flatpak%firefox
    alt, f1 = ~/yol/firefox.AppImage

Dəyişikliklər yadda saxlananda `system786-shortcuts-daemon` faylın
dəyişdiyini görüb avtomatik yenidən yükləyir.
"""

from __future__ import annotations

import argparse
import os
import sys
import threading
from pathlib import Path

HERE = Path(__file__).resolve().parent
for candidate in (HERE, Path("/usr/local/lib/system786")):
    if (candidate / "system786_common.py").is_file():
        sys.path.insert(0, str(candidate))
        break

import gi  # noqa: E402

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk, Pango  # noqa: E402

import system786_common as common  # noqa: E402

CSS = b"""
.system786-title { font-size: 14pt; font-weight: bold; }
.system786-section-title { font-weight: bold; }
.system786-combo { font-family: monospace; font-weight: bold; }
.system786-target { font-family: monospace; }
.system786-hint { opacity: 0.78; }
.system786-error { color: #d64545; }
.system786-ok { color: #2d9d55; }
.shortcut-row { padding: 6px 8px; }
"""


def log(message: str) -> None:
    print(f"system786-shortcuts: {message}", file=sys.stderr, flush=True)


class ShortcutsWindow(Gtk.Window):
    def __init__(self) -> None:
        super().__init__(title="system786 Qısa Yollar")
        self.set_default_size(860, 680)
        self.set_size_request(680, 520)
        self.set_icon_name("preferences-desktop-keyboard-shortcuts")
        self.set_position(Gtk.WindowPosition.CENTER)

        self.shortcuts: list[common.Shortcut] = []
        self.editing_index: int | None = None
        self.dirty = False
        self._loading = False

        self._install_css()
        self._build_header()
        self._build_ui()
        self.connect("delete-event", self._on_delete_event)
        self.connect("key-press-event", self._on_key_press)
        self._load()

    # ------------------------------------------------------------------ UI setup
    def _install_css(self) -> None:
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        screen = Gdk.Screen.get_default()
        if screen is not None:
            Gtk.StyleContext.add_provider_for_screen(
                screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            )

    def _build_header(self) -> None:
        header = Gtk.HeaderBar()
        header.set_show_close_button(True)
        header.set_title("system786 Qısa Yollar")
        header.set_subtitle("Limitsiz qlobal qısa yollar")

        reload_btn = Gtk.Button.new_with_label("Yenidən yüklə")
        reload_btn.set_tooltip_text("Konfiqurasiyanı diskdən yenidən oxu")
        reload_btn.connect("clicked", self._on_reload)
        header.pack_start(reload_btn)

        self.save_btn = Gtk.Button.new_with_label("Yadda saxla")
        self.save_btn.get_style_context().add_class("suggested-action")
        self.save_btn.set_tooltip_text("Qısa yolları ~/.config/system786/shortcuts.conf faylına yaz")
        self.save_btn.connect("clicked", self._on_save)
        header.pack_end(self.save_btn)
        self.set_titlebar(header)

    def _build_ui(self) -> None:
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        root.set_margin_top(16)
        root.set_margin_bottom(16)
        root.set_margin_start(18)
        root.set_margin_end(18)
        self.add(root)

        intro = Gtk.Label()
        intro.set_markup(
            "<span size='large' weight='bold'>Qlobal qısa yollar</span>\n"
            "Konfiqurasiya formatı: <tt>ctrl, i, o = apt%firefox</tt>\n"
            "Dəstəklənən hədəflər: <tt>apt%tətbiq</tt>, "
            "<tt>flatpak%tətbiq</tt> və <tt>~/yol/fayl.AppImage</tt>. "
            "Say limiti yoxdur — istənilən qədər qısa yol əlavə edə bilərsiniz."
        )
        intro.set_line_wrap(True)
        intro.set_xalign(0)
        intro.set_selectable(False)
        intro.get_style_context().add_class("system786-hint")
        root.pack_start(intro, False, False, 0)

        list_frame = Gtk.Frame(label="Mövcud qısa yollar")
        list_frame.get_style_context().add_class("system786-section-title")
        list_frame.set_vexpand(True)
        scroller = Gtk.ScrolledWindow()
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        scroller.set_shadow_type(Gtk.ShadowType.IN)
        self.listbox = Gtk.ListBox()
        self.listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        self.listbox.set_activate_on_single_click(False)
        scroller.add(self.listbox)
        list_frame.add(scroller)
        root.pack_start(list_frame, True, True, 0)

        form_frame = Gtk.Frame(label="Yeni qısa yol")
        form_frame.get_style_context().add_class("system786-section-title")
        self.form_frame = form_frame
        form_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        form_box.set_margin_top(10)
        form_box.set_margin_bottom(10)
        form_box.set_margin_start(10)
        form_box.set_margin_end(10)

        grid = Gtk.Grid()
        grid.set_column_spacing(10)
        grid.set_row_spacing(8)

        combo_label = Gtk.Label(label="Düymələr:")
        combo_label.set_xalign(1)
        combo_label.set_size_request(92, -1)
        grid.attach(combo_label, 0, 0, 1, 1)
        self.combo_entry = Gtk.Entry()
        self.combo_entry.set_placeholder_text("məs. ctrl, i, o")
        self.combo_entry.set_hexpand(True)
        self.combo_entry.connect("changed", self._update_preview)
        self.combo_entry.connect("activate", lambda *_: self.target_entry.grab_focus())
        grid.attach(self.combo_entry, 1, 0, 1, 1)

        target_label = Gtk.Label(label="Hədəf:")
        target_label.set_xalign(1)
        grid.attach(target_label, 0, 1, 1, 1)
        self.target_entry = Gtk.Entry()
        self.target_entry.set_placeholder_text(
            "apt%firefox, flatpak%firefox və ya ~/yol/firefox.AppImage"
        )
        self.target_entry.set_hexpand(True)
        self.target_entry.connect("changed", self._update_preview)
        self.target_entry.connect("activate", lambda *_: self._on_add_or_update(None))
        grid.attach(self.target_entry, 1, 1, 1, 1)

        self.preview_label = Gtk.Label()
        self.preview_label.set_xalign(0)
        self.preview_label.set_selectable(True)
        self.preview_label.get_style_context().add_class("system786-hint")
        grid.attach(self.preview_label, 1, 2, 1, 1)
        form_box.pack_start(grid, False, False, 0)

        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.add_btn = Gtk.Button.new_with_label("Əlavə et")
        self.add_btn.get_style_context().add_class("suggested-action")
        self.add_btn.connect("clicked", self._on_add_or_update)
        actions.pack_start(self.add_btn, False, False, 0)

        self.cancel_edit_btn = Gtk.Button.new_with_label("Redaktəni ləğv et")
        self.cancel_edit_btn.set_no_show_all(True)
        self.cancel_edit_btn.connect("clicked", lambda *_: self._cancel_edit())
        actions.pack_start(self.cancel_edit_btn, False, False, 0)
        form_box.pack_start(actions, False, False, 0)

        form_frame.add(form_box)
        root.pack_start(form_frame, False, False, 0)

        self.status_label = Gtk.Label()
        self.status_label.set_xalign(0)
        self.status_label.set_line_wrap(True)
        root.pack_start(self.status_label, False, False, 0)

    # ------------------------------------------------------------------ data
    def _effective_path(self) -> Path:
        user_path = common.shortcuts_config_path()
        if not user_path.is_file() and common.default_shortcuts_config_path().is_file():
            return common.default_shortcuts_config_path()
        return user_path

    def _load(self) -> None:
        self._loading = True
        shortcuts, errors = common.load_shortcuts()
        self.shortcuts = list(shortcuts)
        self.editing_index = None
        self.dirty = False
        self._render_list()
        path = self._effective_path()
        if errors:
            details = "; ".join(f"{line}: {msg}" for line, msg in errors[:3])
            more = f" (+{len(errors) - 3})" if len(errors) > 3 else ""
            self._show_status(
                f"{len(shortcuts)} qısa yol yükləndi, {len(errors)} sətir xətalıdır: "
                f"{details}{more}",
                error=True,
            )
        else:
            self._show_status(
                f"{len(shortcuts)} qısa yol yükləndi ({path}). "
                "Dəyişiklikləri 'Yadda saxla' ilə tətbiq edin.",
                error=False,
            )
        self._clear_form()
        self.save_btn.set_sensitive(self.dirty)
        self._loading = False

    def _render_list(self) -> None:
        for child in list(self.listbox.get_children()):
            self.listbox.remove(child)

        if not self.shortcuts:
            row = Gtk.ListBoxRow()
            row.set_selectable(False)
            row.set_activatable(False)
            empty = Gtk.Label(
                label=(
                    "Hələ qlobal qısa yol yoxdur.\n"
                    "Aşağıdakı formada yeni qısa yol əlavə edin, məsələn: "
                    "ctrl, i, o = apt%firefox"
                )
            )
            empty.set_line_wrap(True)
            empty.set_justify(Gtk.Justification.CENTER)
            empty.set_margin_top(28)
            empty.set_margin_bottom(28)
            empty.get_style_context().add_class("system786-hint")
            row.add(empty)
            self.listbox.add(row)
            self.listbox.show_all()
            return

        for index, shortcut in enumerate(self.shortcuts):
            row = Gtk.ListBoxRow()
            row.set_selectable(False)
            row.set_activatable(False)
            row.get_style_context().add_class("shortcut-row")

            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            box.set_margin_top(5)
            box.set_margin_bottom(5)
            box.set_margin_start(8)
            box.set_margin_end(8)

            combo = Gtk.Label()
            combo.set_markup(
                f"<b>{GLib.markup_escape_text(shortcut.combo)}</b>"
            )
            combo.get_style_context().add_class("system786-combo")
            combo.set_size_request(190, -1)
            combo.set_xalign(0)
            combo.set_tooltip_text(shortcut.combo)
            box.pack_start(combo, False, False, 0)

            target = Gtk.Label()
            target.set_text(shortcut.target_text)
            target.set_ellipsize(Pango.EllipsizeMode.END)
            target.set_xalign(0)
            target.set_hexpand(True)
            target.set_tooltip_text(shortcut.target_text)
            target.get_style_context().add_class("system786-target")
            box.pack_start(target, True, True, 0)

            run_btn = Gtk.Button.new_with_label("İşə sal")
            run_btn.set_tooltip_text("Bu qısa yolun hədəfini sınayıb işə sal")
            run_btn.connect("clicked", self._on_run_shortcut, index)
            box.pack_start(run_btn, False, False, 0)

            edit_btn = Gtk.Button.new_with_label("Redaktə")
            edit_btn.connect("clicked", lambda _b, i=index: self._begin_edit(i))
            box.pack_start(edit_btn, False, False, 0)

            delete_btn = Gtk.Button.new_with_label("Sil")
            delete_btn.get_style_context().add_class("destructive-action")
            delete_btn.connect("clicked", self._on_delete_shortcut, index)
            box.pack_start(delete_btn, False, False, 0)

            row.add(box)
            self.listbox.add(row)
        self.listbox.show_all()

    # ------------------------------------------------------------------ form
    def _clear_form(self) -> None:
        self.combo_entry.set_text("")
        self.target_entry.set_text("")
        self.preview_label.set_text("")
        self.editing_index = None
        self.add_btn.set_label("Əlavə et")
        self.form_frame.set_label("Yeni qısa yol")
        self.cancel_edit_btn.hide()
        self.cancel_edit_btn.set_no_show_all(True)

    def _update_preview(self, *_args: object) -> None:
        combo = self.combo_entry.get_text().strip()
        target = self.target_entry.get_text().strip()
        if combo and target:
            self.preview_label.set_text(f"{combo} = {target}")
        elif combo and "=" in combo:
            self.preview_label.set_text(combo)
        else:
            self.preview_label.set_text("")

    def _parse_form(self) -> common.Shortcut | None:
        combo = self.combo_entry.get_text().strip()
        target = self.target_entry.get_text().strip()
        if "=" in combo and not target:
            combo, target = combo.split("=", 1)
            combo = combo.strip()
            target = target.strip()
        elif "=" in combo:
            # Accept a complete pasted line in the first field.
            left, right = combo.split("=", 1)
            combo, target = left.strip(), right.strip()
        if not combo:
            self._show_status("Düymə kombinasiyasını daxil edin.", error=True)
            self.combo_entry.grab_focus()
            return None
        if not target:
            self._show_status("Hədəfi daxil edin (məs. apt%firefox).", error=True)
            self.target_entry.grab_focus()
            return None
        line = f"{combo} = {target}"
        try:
            shortcut = common.parse_shortcut_line(line, 1)
        except (common.ShortcutParseError, common.TargetError) as exc:
            self._show_status(str(exc), error=True)
            return None
        if shortcut is None:
            self._show_status("Boş qısa yol yararsızdır.", error=True)
            return None
        for index, existing in enumerate(self.shortcuts):
            if self.editing_index is not None and index == self.editing_index:
                continue
            if existing.identity == shortcut.identity:
                self._show_status(
                    f"'{shortcut.combo}' artıq mövcud qısa yoldur.", error=True
                )
                return None
        return shortcut

    def _on_add_or_update(self, *_args: object) -> None:
        shortcut = self._parse_form()
        if shortcut is None:
            return
        if self.editing_index is not None and 0 <= self.editing_index < len(self.shortcuts):
            self.shortcuts[self.editing_index] = shortcut
            action = "Yeniləndi"
        else:
            self.shortcuts.append(shortcut)
            action = "Əlavə olundu"
        self.dirty = True
        self._clear_form()
        self._render_list()
        self.save_btn.set_sensitive(True)
        self._show_status(
            f"{action}: {shortcut.format_line()} — yadda saxlamaq üçün "
            "'Yadda saxla' düyməsini basın.",
            error=False,
        )
        self.combo_entry.grab_focus()

    def _begin_edit(self, index: int) -> None:
        if not (0 <= index < len(self.shortcuts)):
            return
        shortcut = self.shortcuts[index]
        self.editing_index = index
        self.combo_entry.set_text(shortcut.combo)
        self.target_entry.set_text(shortcut.target_text)
        self.add_btn.set_label("Yenilə")
        self.form_frame.set_label("Qısa yolu redaktə et")
        self.cancel_edit_btn.set_no_show_all(False)
        self.cancel_edit_btn.show()
        self.combo_entry.grab_focus()
        self._update_preview()

    def _cancel_edit(self) -> None:
        self._clear_form()
        self._show_status("Redaktə ləğv edildi.", error=False)

    def _on_delete_shortcut(self, _button: Gtk.Button, index: int) -> None:
        if not (0 <= index < len(self.shortcuts)):
            return
        removed = self.shortcuts.pop(index)
        if self.editing_index == index:
            self._clear_form()
        elif self.editing_index is not None and self.editing_index > index:
            self.editing_index -= 1
        self.dirty = True
        self._render_list()
        self.save_btn.set_sensitive(True)
        self._show_status(
            f"Silindi: {removed.format_line()} — yadda saxlamaq üçün "
            "'Yadda saxla' düyməsini basın.",
            error=False,
        )

    # ------------------------------------------------------------------ actions
    def _on_run_shortcut(self, _button: Gtk.Button, index: int) -> None:
        if not (0 <= index < len(self.shortcuts)):
            return
        shortcut = self.shortcuts[index]
        try:
            resolved = common.resolve_target(shortcut.target_text)
            proc = common.launch_resolved(resolved)
        except Exception as exc:  # noqa: BLE001
            self._show_status(
                f"{shortcut.combo} → {shortcut.target_text}: {exc}", error=True
            )
            return
        threading.Thread(target=proc.wait, daemon=True).start()
        self._show_status(
            f"İşə salındı: {shortcut.combo} → {resolved.name}", error=False
        )

    def _on_save(self, *_args: object) -> None:
        try:
            common.save_shortcuts(self.shortcuts)
        except OSError as exc:
            self._show_status(f"Yadda saxlamaq mümkün olmadı: {exc}", error=True)
            return
        self.dirty = False
        self.save_btn.set_sensitive(False)
        path = common.shortcuts_config_path()
        self._show_status(
            f"{len(self.shortcuts)} qısa yol yadda saxlandı: {path}. "
            "Fon xidməti dəyişikliyi avtomatik götürəcək.",
            error=False,
        )

    def _on_reload(self, *_args: object) -> None:
        if self.dirty:
            if not self._confirm_discard("Yadda saxlanmamış dəyişikliklər silinsin?"):
                return
        self._load()

    def _show_status(self, message: str, error: bool) -> None:
        self.status_label.set_text(message)
        style = self.status_label.get_style_context()
        if error:
            style.remove_class("system786-ok")
            style.add_class("system786-error")
        else:
            style.remove_class("system786-error")
            style.add_class("system786-ok")

    def _confirm_discard(self, message: str) -> bool:
        dialog = Gtk.MessageDialog(
            transient_for=self,
            modal=True,
            message_type=Gtk.MessageType.QUESTION,
            buttons=Gtk.ButtonsType.YES_NO,
            text=message,
        )
        dialog.set_title("system786 Qısa Yollar")
        response = dialog.run()
        dialog.destroy()
        return response == Gtk.ResponseType.YES

    def _on_delete_event(self, *_args: object) -> bool:
        if self.dirty and not self._confirm_discard(
            "Yadda saxlanmamış dəyişikliklər var. Yenə də bağlansın?"
        ):
            return True
        Gtk.main_quit()
        return False

    def _on_key_press(self, _widget: Gtk.Widget, event: Gdk.EventKey) -> bool:
        state = event.state & Gtk.accelerator_get_default_mod_mask()
        keyval = event.keyval
        if state == Gdk.ModifierType.CONTROL_MASK and keyval in (
            Gdk.KEY_s,
            Gdk.KEY_S,
        ):
            if self.save_btn.get_sensitive():
                self._on_save()
            return True
        if keyval == Gdk.KEY_Escape and self.editing_index is not None:
            self._cancel_edit()
            return True
        return False


def print_list() -> int:
    shortcuts, errors = common.load_shortcuts()
    for shortcut in shortcuts:
        print(shortcut.format_line())
    for line_no, message in errors:
        print(f"{line_no}: {message}", file=sys.stderr)
    return 1 if errors else 0


def main() -> int:
    parser = argparse.ArgumentParser(description="system786 qısa yollar tənzimləməsi")
    parser.add_argument(
        "--list",
        action="store_true",
        help="Qısa yolları göstər və çıx (GUI açmadan)",
    )
    args = parser.parse_args()
    if args.list:
        return print_list()

    GLib.set_prgname("system786-shortcuts")
    app = ShortcutsWindow()
    app.show_all()
    app.combo_entry.grab_focus()
    Gtk.main()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
