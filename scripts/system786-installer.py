#!/usr/bin/env python3
"""system786 Quraşdırıcı — GTK4 GUI for installing system786 onto an SSD/HDD.

The heavy lifting is done by /usr/local/bin/system786-install (run as root via
sudo).  This window lists candidate disks, requires an explicit confirmation
that the selected disk will be erased, streams the installer log and offers a
reboot button when installation succeeds.
"""

import os
import subprocess
import threading

import gi

gi.require_version("Gtk", "4.0")
from gi.repository import Gio, GLib, Gtk  # noqa: E402

INSTALLER = "/usr/local/bin/system786-install"


def run_capture(cmd):
    try:
        proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=5)
        return proc.stdout.strip() if proc.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        return ""


def resolve_disk(dev):
    while dev and os.path.exists(dev):
        pk = run_capture(["lsblk", "-no", "PKNAME", dev]).splitlines()
        pk = pk[0].strip() if pk else ""
        if not pk:
            break
        dev = "/dev/" + pk
    return dev


def live_disks():
    found = set()
    for target in ("/opt/system786-live/cdrom", "/cdrom", "/"):
        src = run_capture(["findmnt", "-n", "-o", "SOURCE", "--target", target])
        if src.startswith("/dev/"):
            disk = resolve_disk(src)
            if os.path.exists(disk):
                found.add(disk)
    return found


def list_disks():
    disks = []
    live = live_disks()
    try:
        proc = subprocess.run(
            ["lsblk", "-nrpo", "NAME,SIZE,TYPE,MODEL"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=5,
        )
        lines = proc.stdout.splitlines()
    except (OSError, subprocess.TimeoutExpired):
        lines = []
    for line in lines:
        parts = line.split(None, 3)
        if len(parts) < 3:
            continue
        name, size, kind = parts[0], parts[1], parts[2]
        model = parts[3].strip() if len(parts) > 3 else ""
        if kind != "disk":
            continue
        if name.startswith(("/dev/loop", "/dev/ram", "/dev/zram", "/dev/sr", "/dev/fd", "/dev/md")):
            continue
        if name in live:
            continue
        if not os.path.exists(name):
            continue
        label = f"{name}  —  {size}"
        if model:
            label += f"  —  {model}"
        disks.append((name, label))
    return disks


class InstallerWindow(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app)
        self.set_title("system786 Quraşdırıcı")
        self.set_default_size(820, 720)
        self.set_size_request(620, 560)

        self.disks = []
        self.proc = None
        self.pulse_id = None
        self.running = False
        self.success = False

        header = Gtk.HeaderBar()
        self.set_titlebar(header)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        root.set_margin_top(12)
        root.set_margin_bottom(12)
        root.set_margin_start(14)
        root.set_margin_end(14)
        self.set_child(root)

        intro = Gtk.Label(
            label=(
                "system786-nı daxili SSD/HDD-yə quraşdırın ki, gələcəkdə live USB "
                "olmadan birbaşa diskdən açılsın.\n"
                "GPT sxemi: 1 MiB BIOS boot + 512 MiB EFI (FAT32) + qalan hissə ext4. "
                "Həm BIOS, həm də UEFI boot dəstəklənir."
            )
        )
        intro.set_wrap(True)
        intro.set_xalign(0)
        root.append(intro)

        warning = Gtk.Label(
            label=(
                "DİQQƏT: Seçilmiş disk TAM FORMATLANACAQ. Üzərindəki bütün fayllar, "
                "oyunlar və əməliyyat sistemləri geri qaytarılmadan silinəcək!"
            )
        )
        warning.set_wrap(True)
        warning.set_xalign(0)
        warning.add_css_class("error")
        root.append(warning)

        disk_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        disk_row.append(Gtk.Label(label="Hədəf disk:"))
        self.dropdown = Gtk.DropDown.new_from_strings(["(disk axtarılır...)"])
        self.dropdown.set_hexpand(True)
        self.dropdown.connect("notify::selected", lambda *_: self.update_sensitivity())
        disk_row.append(self.dropdown)
        self.refresh_btn = Gtk.Button.new_with_label("Yenilə")
        self.refresh_btn.connect("clicked", lambda *_: self.refresh_disks())
        disk_row.append(self.refresh_btn)
        root.append(disk_row)

        self.confirm = Gtk.CheckButton(
            label="Bütün məlumatların silinəcəyini başa düşürəm və bu diski formatlayıb system786 quraşdırmaq istəyirəm."
        )
        self.confirm.set_wrap(True)
        self.confirm.connect("toggled", lambda *_: self.update_sensitivity())
        root.append(self.confirm)

        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.install_btn = Gtk.Button.new_with_label("SSD-yə quraşdır")
        self.install_btn.add_css_class("suggested-action")
        self.install_btn.connect("clicked", self.on_install)
        actions.append(self.install_btn)

        self.reboot_btn = Gtk.Button.new_with_label("Yenidən başlat")
        self.reboot_btn.add_css_class("destructive-action")
        self.reboot_btn.set_visible(False)
        self.reboot_btn.connect("clicked", self.on_reboot)
        actions.append(self.reboot_btn)
        root.append(actions)

        self.status = Gtk.Label(label="Hədəf disk seçin və təsdiq qutusunu işarələyin.")
        self.status.set_wrap(True)
        self.status.set_xalign(0)
        root.append(self.status)

        self.progress = Gtk.ProgressBar()
        self.progress.set_visible(False)
        root.append(self.progress)

        log_frame = Gtk.Frame(label="Quraşdırma jurnalı")
        log_frame.set_vexpand(True)
        scroller = Gtk.ScrolledWindow()
        scroller.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        scroller.set_vexpand(True)
        self.log_view = Gtk.TextView()
        self.log_view.set_editable(False)
        self.log_view.set_cursor_visible(False)
        self.log_view.set_wrap_mode(Gtk.WrapMode.WORD_CHAR)
        self.log_view.add_css_class("monospace")
        self.log_buffer = self.log_view.get_buffer()
        scroller.set_child(self.log_view)
        log_frame.set_child(scroller)
        root.append(log_frame)

        self.connect("close-request", self.on_close)
        self.refresh_disks()

    def selected_disk(self):
        idx = self.dropdown.get_selected()
        if idx == Gtk.INVALID_LIST_POSITION or idx >= len(self.disks):
            return None
        return self.disks[idx][0]

    def update_sensitivity(self):
        has_disk = self.selected_disk() is not None
        self.install_btn.set_sensitive(
            (not self.running) and has_disk and self.confirm.get_active()
        )
        self.refresh_btn.set_sensitive(not self.running)
        self.dropdown.set_sensitive(not self.running)
        self.confirm.set_sensitive(not self.running)

    def refresh_disks(self):
        if self.running:
            return
        self.disks = list_disks()
        if self.disks:
            labels = [label for _dev, label in self.disks]
            self.status.set_text(f"{len(self.disks)} uyğun disk tapıldı.")
        else:
            labels = ["(uyğun disk tapılmadı — SSD/HDD qoşulubmu?)"]
            self.status.set_text(
                "Hədəf disk tapılmadı. Live USB-nin özü siyahıdan çıxarılıb."
            )
        self.dropdown.set_model(Gtk.StringList.new(labels))
        self.dropdown.set_selected(0)
        self.update_sensitivity()

    def append_log(self, text):
        end = self.log_buffer.get_end_iter()
        self.log_buffer.insert(end, text + "\n")
        mark = self.log_buffer.create_mark(None, self.log_buffer.get_end_iter(), False)
        self.log_view.scroll_mark_onscreen(mark)
        self.log_buffer.delete_mark(mark)
        return False

    def pulse(self):
        if self.running:
            self.progress.pulse()
            return True
        self.pulse_id = None
        return False

    def on_install(self, *_args):
        dev = self.selected_disk()
        if not dev or self.running:
            return
        if not self.confirm.get_active():
            return
        self.running = True
        self.success = False
        self.reboot_btn.set_visible(False)
        self.log_buffer.set_text("")
        self.status.set_text(f"{dev} formatlanır və system786 quraşdırılır...")
        self.progress.set_visible(True)
        self.progress.pulse()
        if self.pulse_id is None:
            self.pulse_id = GLib.timeout_add(150, self.pulse)
        self.update_sensitivity()

        cmd = [INSTALLER, "--disk", dev, "--yes"]
        if os.geteuid() != 0:
            cmd = ["sudo", "-n"] + cmd
        try:
            self.proc = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                encoding="utf-8",
                errors="replace",
                bufsize=1,
            )
        except OSError as err:
            self.on_finished(127, str(err))
            return
        threading.Thread(target=self._read_output, args=(self.proc,), daemon=True).start()

    def _read_output(self, proc):
        try:
            if proc.stdout is not None:
                for line in proc.stdout:
                    GLib.idle_add(self.append_log, line.rstrip("\n"))
        finally:
            rc = proc.wait()
            GLib.idle_add(self.on_finished, rc, None)

    def on_finished(self, rc, err):
        self.running = False
        if self.pulse_id is not None:
            GLib.source_remove(self.pulse_id)
            self.pulse_id = None
        self.progress.set_fraction(1.0 if rc == 0 else 0.0)
        if rc == 0:
            self.success = True
            self.status.set_text(
                "Quraşdırma tamamlandı! USB/ISO-nu çıxarın və kompüteri yenidən başladın. "
                "Sistem SSD-dən açılacaq (UEFI-də Secure Boot söndürülməlidir)."
            )
            self.append_log("\n=== Quraşdırma uğurla tamamlandı ===")
            self.reboot_btn.set_visible(True)
        else:
            if err:
                self.append_log(f"\nXƏTA: {err}")
            self.append_log(f"\n=== Quraşdırma uğursuz oldu (kod {rc}) ===")
            self.status.set_text(
                f"Quraşdırma uğursuz oldu (kod {rc}). Yuxarıdakı jurnalı yoxlayın."
            )
            self.progress.set_visible(False)
        self.confirm.set_active(False)
        self.update_sensitivity()
        return False

    def on_reboot(self, *_args):
        cmd = [INSTALLER, "--reboot"]
        if os.geteuid() != 0:
            cmd = ["sudo", "-n"] + cmd
        try:
            subprocess.Popen(cmd)
        except OSError:
            subprocess.Popen(["systemctl", "reboot"])

    def on_close(self, *_args):
        if self.running:
            self.status.set_text("Quraşdırma davam edir; bitməmiş bağlamayın.")
            return True
        return False


class InstallerApp(Gtk.Application):
    def __init__(self):
        super().__init__(
            application_id="org.system786.Installer",
            flags=Gio.ApplicationFlags.NON_UNIQUE,
        )
        self.window = None

    def do_activate(self):
        if self.window is None:
            self.window = InstallerWindow(self)
        self.window.present()


if __name__ == "__main__":
    app = InstallerApp()
    try:
        app.run(None)
    except KeyboardInterrupt:
        pass
