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
    out = run_capture(["lsblk", "-srpno", "NAME,TYPE", dev])
    for line in out.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1] == "disk":
            return parts[0]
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
        self.set_default_size(820, 780)
        self.set_size_request(640, 600)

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
                "GPT sxemi: 1 MiB BIOS boot + 512 MiB EFI (FAT32) + qalan hissə ext4 "
                "və /swapfile. İstəyə görə LUKS2 disk şifrələməsi (ayrıca /boot). "
                "Həm BIOS, həm də UEFI boot dəstəklənir; root hesabı kilidlənir."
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

        def add_password_row(label_text, placeholder):
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            label = Gtk.Label(label=label_text)
            label.set_size_request(250, -1)
            label.set_xalign(0)
            row.append(label)
            entry = Gtk.Entry()
            entry.set_visibility(False)
            entry.set_input_purpose(Gtk.InputPurpose.PASSWORD)
            entry.set_placeholder_text(placeholder)
            entry.set_hexpand(True)
            row.append(entry)
            confirm_entry = Gtk.Entry()
            confirm_entry.set_visibility(False)
            confirm_entry.set_input_purpose(Gtk.InputPurpose.PASSWORD)
            confirm_entry.set_placeholder_text("Təkrar")
            confirm_entry.set_size_request(170, -1)
            row.append(confirm_entry)
            return row, entry, confirm_entry

        live_row, self.live_pw, self.live_pw2 = add_password_row(
            "Live istifadəçi parolu (boş = təsadüfi):", "yeni parol"
        )
        root.append(live_row)

        self.encrypt = Gtk.CheckButton(
            label="Diski LUKS2 ilə şifrələ (ayrıca /boot yaradılır, açılışda LUKS parolu soruşulacaq)"
        )
        self.encrypt.set_wrap(True)
        self.encrypt.connect("toggled", lambda *_: self.update_sensitivity())
        root.append(self.encrypt)

        luks_row, self.luks_pw, self.luks_pw2 = add_password_row(
            "LUKS şifrələmə parolu:", "LUKS parolu"
        )
        root.append(luks_row)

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
        self.encrypt.set_sensitive(not self.running)
        self.live_pw.set_sensitive(not self.running)
        self.live_pw2.set_sensitive(not self.running)
        luks_active = (not self.running) and self.encrypt.get_active()
        self.luks_pw.set_sensitive(luks_active)
        self.luks_pw2.set_sensitive(luks_active)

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
        live_pw = self.live_pw.get_text()
        live_pw2 = self.live_pw2.get_text()
        if live_pw or live_pw2:
            if not live_pw or live_pw != live_pw2:
                self.status.set_text("Live parolu ilə təkrarı uyğun deyil (və ya boşdur).")
                return
        encrypt = self.encrypt.get_active()
        luks_pw = ""
        luks_pw2 = ""
        if encrypt:
            luks_pw = self.luks_pw.get_text()
            luks_pw2 = self.luks_pw2.get_text()
            if not luks_pw or luks_pw != luks_pw2:
                self.status.set_text("LUKS parolu və təkrarı boş ola bilməz və uyğun olmalıdır.")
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
        stdin_text = ""
        if live_pw:
            cmd.append("--password-stdin")
            stdin_text += live_pw + "\n"
        if encrypt:
            cmd += ["--encrypt", "--luks-password-stdin"]
            stdin_text += luks_pw + "\n"
        if os.geteuid() != 0:
            cmd = ["sudo", "-n"] + cmd
        try:
            self.proc = subprocess.Popen(
                cmd,
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                encoding="utf-8",
                errors="replace",
                bufsize=1,
            )
            if self.proc.stdin is not None:
                self.proc.stdin.write(stdin_text)
                self.proc.stdin.close()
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
        self.live_pw.set_text("")
        self.live_pw2.set_text("")
        self.luks_pw.set_text("")
        self.luks_pw2.set_text("")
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
