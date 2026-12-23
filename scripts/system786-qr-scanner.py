#!/usr/bin/env python3
# system786 QR kod oxuyucu — webcam preview + QR/barcode decoding.
# Uses GStreamer (v4l2src) for capture, zbarimg for decoding and GTK4/Libadwaita-
# compatible widgets, so it runs natively in the COSMIC Wayland session.

import glob
import os
import re
import subprocess
import tempfile
import threading
import time

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Gdk", "4.0")
gi.require_version("Gst", "1.0")
gi.require_version("GstApp", "1.0")
from gi.repository import Gdk, Gio, GLib, Gst, GstApp, Gtk  # noqa: E402

try:
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf  # noqa: E402
except Exception:  # pragma: no cover - optional fallback
    GdkPixbuf = None

Gst.init(None)


def list_cameras():
    devs = sorted(glob.glob("/dev/video*"), key=lambda p: (len(p), p))
    return devs


def camera_label(dev):
    name = os.path.basename(dev)
    try:
        with open(f"/sys/class/video4linux/{name}/name", encoding="utf-8") as f:
            return f"{dev} — {f.read().strip()}"
    except OSError:
        return dev


def decode_with_zbar(path):
    try:
        proc = subprocess.run(
            ["zbarimg", "--raw", "--quiet", path],
            capture_output=True,
            text=True,
            timeout=3,
        )
    except (OSError, subprocess.TimeoutExpired):
        return []
    return [line.strip() for line in proc.stdout.splitlines() if line.strip()]


def looks_openable(text):
    if re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*://", text):
        return True
    if text.startswith("www."):
        return True
    return os.path.exists(os.path.expanduser(text))


def open_target(text):
    target = text.strip()
    if target.startswith("www."):
        target = "https://" + target
    if not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*://", target):
        if os.path.exists(os.path.expanduser(target)):
            target = os.path.abspath(os.path.expanduser(target))
            target = "file://" + target
        else:
            target = "https://" + target
    try:
        Gio.AppInfo.launch_default_for_uri(target, None)
    except Exception:
        subprocess.Popen(["xdg-open", target])


class QrScannerWindow(Gtk.ApplicationWindow):
    def __init__(self, app):
        super().__init__(application=app)
        self.set_title("system786 QR Kod Oxuyucu")
        self.set_default_size(780, 720)

        self.pipeline = None
        self.sink = None
        self.running = False
        self.decoding = False
        self.last_decode = 0.0
        self.last_result = ""
        self.cameras = []

        header = Gtk.HeaderBar()
        self.set_titlebar(header)

        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        root.set_margin_top(12)
        root.set_margin_bottom(12)
        root.set_margin_start(12)
        root.set_margin_end(12)
        self.set_child(root)

        controls = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        controls.append(Gtk.Label(label="Kamera:"))
        self.dropdown = Gtk.DropDown.new_from_strings(["(veb-kamera axtarılır...)"])
        self.dropdown.set_hexpand(True)
        self.dropdown.connect("notify::selected", self.on_camera_changed)
        controls.append(self.dropdown)

        self.refresh_btn = Gtk.Button.new_with_label("Yenilə")
        self.refresh_btn.connect("clicked", lambda *_: self.refresh_cameras())
        controls.append(self.refresh_btn)

        self.toggle_btn = Gtk.Button.new_with_label("Başlat")
        self.toggle_btn.connect("clicked", self.on_toggle)
        controls.append(self.toggle_btn)
        root.append(controls)

        preview_frame = Gtk.Frame()
        preview_frame.set_vexpand(True)
        self.picture = Gtk.Picture()
        self.picture.set_content_fit(Gtk.ContentFit.CONTAIN)
        self.picture.set_size_request(640, 440)
        self.picture.set_hexpand(True)
        self.picture.set_vexpand(True)
        preview_frame.set_child(self.picture)
        root.append(preview_frame)

        self.status = Gtk.Label(label="Kamera hazırlanır...")
        self.status.set_xalign(0)
        root.append(self.status)

        result_frame = Gtk.Frame(label="Oxunan mətn")
        result_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        result_box.set_margin_top(8)
        result_box.set_margin_bottom(8)
        result_box.set_margin_start(8)
        result_box.set_margin_end(8)
        self.result_label = Gtk.Label(label="QR kod gözlənilir...")
        self.result_label.set_selectable(True)
        self.result_label.set_wrap(True)
        self.result_label.set_xalign(0)
        scroller = Gtk.ScrolledWindow()
        scroller.set_min_content_height(72)
        scroller.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        scroller.set_child(self.result_label)
        result_box.append(scroller)

        result_buttons = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        self.copy_btn = Gtk.Button.new_with_label("Kopyala")
        self.copy_btn.set_sensitive(False)
        self.copy_btn.connect("clicked", self.on_copy)
        result_buttons.append(self.copy_btn)

        self.open_btn = Gtk.Button.new_with_label("Aç")
        self.open_btn.set_sensitive(False)
        self.open_btn.connect("clicked", self.on_open)
        result_buttons.append(self.open_btn)

        self.image_btn = Gtk.Button.new_with_label("Şəkildən oxu...")
        self.image_btn.connect("clicked", self.on_decode_image)
        result_buttons.append(self.image_btn)

        result_box.append(result_buttons)
        result_frame.set_child(result_box)
        root.append(result_frame)

        self.connect("close-request", self.on_close)
        self.refresh_cameras()

    # --- camera management -------------------------------------------------
    def selected_device(self):
        idx = self.dropdown.get_selected()
        if idx == Gtk.INVALID_LIST_POSITION or idx >= len(self.cameras):
            return None
        return self.cameras[idx]

    def refresh_cameras(self):
        was_running = self.running
        self.stop_camera()
        self.cameras = list_cameras()
        if self.cameras:
            labels = [camera_label(d) for d in self.cameras]
        else:
            labels = ["Veb-kamera tapılmadı (/dev/video*)"]
        self.dropdown.set_model(Gtk.StringList.new(labels))
        self.dropdown.set_selected(0)
        if self.cameras:
            self.status.set_text(f"{len(self.cameras)} kamera tapıldı")
            if was_running:
                self.start_camera()
        else:
            self.status.set_text(
                "Veb-kamera tapılmadı. USB kamera qoşun və 'Yenilə' düyməsini basın."
            )

    def on_camera_changed(self, *_args):
        if self.running:
            self.stop_camera()
            self.start_camera()

    def on_toggle(self, *_args):
        if self.running:
            self.stop_camera()
        else:
            self.start_camera()

    def create_pipeline(self, dev):
        desc = (
            f"v4l2src device={dev} ! "
            "videoconvert ! videoscale ! "
            "video/x-raw,width=640,height=480 ! "
            "jpegenc quality=80 ! "
            "appsink name=sink emit-signals=true max-buffers=2 drop=true sync=false"
        )
        return Gst.parse_launch(desc)

    def start_camera(self):
        dev = self.selected_device()
        if not dev:
            self.status.set_text("Veb-kamera tapılmadı.")
            return
        self.stop_camera()
        try:
            pipeline = self.create_pipeline(dev)
        except GLib.Error as err:
            self.status.set_text(f"Kamera pipelinesi qurulmadı: {err.message}")
            return

        sink = pipeline.get_by_name("sink")
        sink.connect("new-sample", self.on_new_sample)
        bus = pipeline.get_bus()
        bus.add_signal_watch()
        bus.connect("message::error", self.on_bus_message)
        bus.connect("message::eos", self.on_bus_message)

        self.pipeline = pipeline
        self.sink = sink
        ret = pipeline.set_state(Gst.State.PLAYING)
        if ret == Gst.StateChangeReturn.FAILURE:
            self.status.set_text(f"Kamera açılmadı: {dev}")
            self.stop_camera()
            return
        self.running = True
        self.toggle_btn.set_label("Dayandır")
        self.status.set_text(f"Kamera işləyir: {dev} — QR kodu kameraya tutun")
        self.result_label.set_text("QR kod gözlənilir...")
        self.last_result = ""

    def stop_camera(self):
        if self.pipeline is not None:
            try:
                self.pipeline.set_state(Gst.State.NULL)
            except Exception:
                pass
        self.pipeline = None
        self.sink = None
        self.running = False
        if hasattr(self, "toggle_btn"):
            self.toggle_btn.set_label("Başlat")
        if hasattr(self, "picture"):
            self.picture.set_paintable(None)

    def on_bus_message(self, bus, message):
        if message.type == Gst.MessageType.ERROR:
            err, _debug = message.parse_error()
            GLib.idle_add(self.on_pipeline_error, err.message)
        elif message.type == Gst.MessageType.EOS:
            GLib.idle_add(self.on_pipeline_error, "Kamera axını bitdi")

    def on_pipeline_error(self, text):
        self.status.set_text(f"Kamera xətası: {text}")
        self.stop_camera()
        return False

    # --- video frames ------------------------------------------------------
    def on_new_sample(self, sink):
        sample = sink.emit("pull-sample")
        if sample is None:
            return Gst.FlowReturn.OK
        buf = sample.get_buffer()
        ok, info = buf.map(Gst.MapFlags.READ)
        if not ok:
            return Gst.FlowReturn.OK
        try:
            data = bytes(info.data)
        finally:
            buf.unmap(info)
        GLib.idle_add(self.on_frame, data)
        return Gst.FlowReturn.OK

    def on_frame(self, data):
        if not self.running:
            return False
        texture = self.decode_texture(data)
        if texture is not None:
            self.picture.set_paintable(texture)
        now = time.monotonic()
        if now - self.last_decode >= 0.5 and not self.decoding:
            self.last_decode = now
            self.decoding = True
            threading.Thread(
                target=self.decode_worker, args=(data,), daemon=True
            ).start()
        return False

    @staticmethod
    def decode_texture(data):
        try:
            return Gdk.Texture.new_from_bytes(GLib.Bytes.new(data))
        except Exception:
            if GdkPixbuf is None:
                return None
            try:
                loader = GdkPixbuf.PixbufLoader.new_with_type("jpeg")
                loader.write(data)
                loader.close()
                pixbuf = loader.get_pixbuf()
                if pixbuf is None:
                    return None
                return Gdk.Texture.new_for_pixbuf(pixbuf)
            except Exception:
                return None

    def decode_worker(self, data):
        fd, path = tempfile.mkstemp(prefix="system786-qr-", suffix=".jpg")
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(data)
            texts = decode_with_zbar(path)
            if texts:
                GLib.idle_add(self.on_decoded, texts)
        finally:
            try:
                os.unlink(path)
            except OSError:
                pass
            GLib.idle_add(self.decode_finished)

    def decode_finished(self):
        self.decoding = False
        return False

    def on_decoded(self, texts):
        joined = "\n".join(texts)
        if joined != self.last_result:
            self.last_result = joined
            self.result_label.set_text(joined)
            self.copy_btn.set_sensitive(True)
            self.open_btn.set_sensitive(any(looks_openable(t) for t in texts))
            self.status.set_text("QR kod uğurla oxundu")
            try:
                Gdk.Display.get_default().beep()
            except Exception:
                pass
        return False

    # --- result actions ----------------------------------------------------
    def on_copy(self, *_args):
        if not self.last_result:
            return
        clipboard = Gdk.Display.get_default().get_clipboard()
        clipboard.set(self.last_result)
        self.status.set_text("Nəticə mübadilə buferinə kopyalandı")

    def on_open(self, *_args):
        if not self.last_result:
            return
        for line in self.last_result.splitlines():
            if looks_openable(line.strip()):
                open_target(line.strip())
                return
        self.status.set_text("Bu mətn üçün açıla bilən URL/fayl yoxdur")

    def on_decode_image(self, *_args):
        try:
            proc = subprocess.run(
                [
                    "zenity",
                    "--file-selection",
                    "--title=QR kod olan şəkli seçin",
                    "--file-filter=Rəkillər | *.png *.jpg *.jpeg *.webp *.bmp *.gif",
                ],
                capture_output=True,
                text=True,
            )
        except OSError as err:
            self.status.set_text(f"Fayl seçicisi açılmadı: {err}")
            return
        if proc.returncode != 0:
            return
        path = proc.stdout.strip()
        if not path:
            return
        texts = decode_with_zbar(path)
        if texts:
            self.on_decoded(texts)
        else:
            self.status.set_text("Şəkildə QR/barkod tapılmadı")

    def on_close(self, *_args):
        self.stop_camera()
        return False


class QrScannerApp(Gtk.Application):
    def __init__(self):
        super().__init__(
            application_id="org.system786.QrScanner",
            flags=Gio.ApplicationFlags.NON_UNIQUE,
        )
        self.window = None

    def do_activate(self):
        if self.window is None:
            self.window = QrScannerWindow(self)
        self.window.present()
        GLib.timeout_add(350, self._autostart_camera)

    def _autostart_camera(self):
        if self.window is not None and not self.window.running:
            self.window.start_camera()
        return False


if __name__ == "__main__":
    app = QrScannerApp()
    try:
        app.run(None)
    except KeyboardInterrupt:
        pass
