#!/usr/bin/env python3
"""system786 qlobal qısa yol daemon-u.

Config: ~/.config/system786/shortcuts.conf
Sətir formatı: `ctrl, i, o = apt%firefox`
Dəstəklənən hədəflər: `apt%tətbiq`, `flatpak%tətbiq`, `~/yol/fayl.AppImage`.

Daemon /dev/input/event* cihazlarını passiv oxuyur (live istifadəçisi `input`
qrupundadır) və kombinasiya tam basıldıqda hədəfi işə salır. Bu, Wayland
compositor-un yalnız modifier + bir düymə formatı ilə məhdudlaşmayan çoxdüyməli
kombinasiyaları da dəstəkləyir.
"""

from __future__ import annotations

import glob
import os
import selectors
import shutil
import signal
import struct
import subprocess
import sys
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
for candidate in (HERE, Path("/usr/local/lib/system786")):
    if (candidate / "system786_common.py").is_file():
        sys.path.insert(0, str(candidate))
        break

import system786_common as common  # noqa: E402

INPUT_EVENT = struct.Struct("llHHi")
EV_KEY = 1
KEY_PRESS = 1
KEY_RELEASE = 0


def log(message: str) -> None:
    print(f"system786-shortcuts: {message}", file=sys.stderr, flush=True)


def notify_error(message: str) -> None:
    notify = shutil.which("notify-send")
    if not notify:
        return
    try:
        proc = subprocess.Popen(
            [notify, "system786 Qısa Yollar", message],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
    except OSError:
        return
    threading.Thread(target=proc.wait, daemon=True).start()


class ShortcutDaemon:
    def __init__(self) -> None:
        self.engine = common.ShortcutEngine([])
        self.selector = selectors.DefaultSelector()
        self.devices: dict[str, tuple[int, bytearray]] = {}
        self.device_pressed: dict[str, set[int]] = {}
        self.code_counts: dict[int, int] = {}
        self.bad_permissions: set[str] = set()
        self.config_mtime: tuple[str, int, int] | None = None
        self.last_scan = 0.0
        self.running = True
        # Load once unconditionally on startup, even if the config was already
        # present when the daemon started (or only the system default exists).
        self.force_reload = True
        self.input_dir = Path(os.environ.get("SYSTEM786_INPUT_DIR", "/dev/input"))

    def _config_watch_path(self) -> Path | None:
        user_path = common.shortcuts_config_path()
        if user_path.is_file():
            return user_path
        default_path = common.default_shortcuts_config_path()
        if default_path.is_file():
            return default_path
        return None

    def _stat_config(self) -> tuple[str, int, int] | None:
        path = self._config_watch_path()
        if path is None:
            return None
        try:
            st = path.stat()
            return (str(path), st.st_mtime_ns, st.st_size)
        except OSError:
            return None

    def reload_config(self) -> None:
        shortcuts, errors = common.load_shortcuts()
        for line_no, message in errors:
            log(f"config {line_no}-ci sətir: {message}")
        if len(self.engine.shortcuts) != len(shortcuts) or self.engine.shortcuts != shortcuts:
            log(f"{len(shortcuts)} qısa yol yükləndi")
        self.engine.set_shortcuts(shortcuts)
        self.force_reload = False

    def reload_if_needed(self) -> None:
        current = self._stat_config()
        if current != self.config_mtime or self.force_reload:
            self.config_mtime = current
            self.reload_config()

    def _close_device(self, path: str) -> None:
        entry = self.devices.pop(path, None)
        if entry is not None:
            fd, _ = entry
            try:
                self.selector.unregister(fd)
            except Exception:
                pass
            try:
                os.close(fd)
            except OSError:
                pass
        for code in list(self.device_pressed.pop(path, set())):
            self._decrement_code(code)

    def refresh_devices(self) -> None:
        paths = sorted(glob.glob(str(self.input_dir / "event*")))
        current = set(paths)
        for path in list(self.devices):
            if path not in current:
                self._close_device(path)
        self.bad_permissions.intersection_update(current)

        for path in paths:
            if path in self.devices:
                continue
            try:
                fd = os.open(path, os.O_RDONLY | os.O_NONBLOCK)
            except PermissionError:
                if path not in self.bad_permissions:
                    self.bad_permissions.add(path)
                    log(f"{path} oxunmur (istifadəçi `input` qrupundadır?)")
                continue
            except OSError:
                continue
            os.set_inheritable(fd, False)
            try:
                self.selector.register(fd, selectors.EVENT_READ, data=path)
            except OSError as exc:
                # e.g. epoll cannot watch certain pseudo devices; drop it
                # cleanly instead of leaking the descriptor and retrying.
                try:
                    os.close(fd)
                except OSError:
                    pass
                if path not in self.bad_permissions:
                    self.bad_permissions.add(path)
                    log(f"{path} izlənə bilmədi: {exc}")
                continue
            self.bad_permissions.discard(path)
            self.devices[path] = (fd, bytearray())
            self.device_pressed[path] = set()

    def _increment_code(self, code: int, path: str) -> None:
        pressed = self.device_pressed.setdefault(path, set())
        if code in pressed:
            # Ignore duplicate/synthetic press events from the same device.
            return
        pressed.add(code)
        count = self.code_counts.get(code, 0)
        self.code_counts[code] = count + 1
        if count == 0:
            self._dispatch(self.engine.key_event(code, KEY_PRESS))

    def _decrement_code(self, code: int, path: str | None = None) -> None:
        if path is not None:
            pressed = self.device_pressed.get(path)
            if pressed is None or code not in pressed:
                # A release from a device that did not press this key (or a
                # duplicate release) must not release another device's key.
                return
            pressed.discard(code)
        count = self.code_counts.get(code, 0)
        if count <= 0:
            self.code_counts.pop(code, None)
            return
        if count == 1:
            self.code_counts.pop(code, None)
            self.engine.key_event(code, KEY_RELEASE)
        else:
            self.code_counts[code] = count - 1

    def _handle_key(self, path: str, code: int, value: int) -> None:
        if value == KEY_PRESS:
            self._increment_code(code, path)
        elif value == KEY_RELEASE:
            self._decrement_code(code, path)

    def _dispatch(self, shortcuts: list[common.Shortcut]) -> None:
        for shortcut in shortcuts:
            thread = threading.Thread(
                target=self._activate, args=(shortcut,), daemon=True
            )
            thread.start()

    def _activate(self, shortcut: common.Shortcut) -> None:
        try:
            target = common.resolve_target(shortcut.target_text)
            proc = common.launch_resolved(target)
        except Exception as exc:  # noqa: BLE001 - keep daemon alive on bad config
            message = f"{shortcut.combo} → {shortcut.target_text}: {exc}"
            log(message)
            notify_error(message)
            return
        # Reap the child when it exits without blocking the daemon loop or
        # calling waitpid(-1, ...) concurrently with Popen in other threads.
        threading.Thread(target=proc.wait, daemon=True).start()

    def _read_device(self, fd: int, path: str) -> None:
        entry = self.devices.get(path)
        if entry is None:
            return
        buffer = entry[1]
        try:
            data = os.read(fd, 8192)
        except BlockingIOError:
            return
        except OSError:
            self._close_device(path)
            return
        if not data:
            self._close_device(path)
            return
        buffer.extend(data)
        while len(buffer) >= INPUT_EVENT.size:
            _, _, event_type, code, value = INPUT_EVENT.unpack_from(buffer)
            del buffer[: INPUT_EVENT.size]
            if event_type == EV_KEY:
                self._handle_key(path, code, value)

    def stop(self, *_args: object) -> None:
        self.running = False

    def request_reload(self, *_args: object) -> None:
        self.force_reload = True

    def run(self) -> int:
        if threading.current_thread() is threading.main_thread():
            signal.signal(signal.SIGTERM, self.stop)
            signal.signal(signal.SIGINT, self.stop)
            signal.signal(signal.SIGHUP, self.request_reload)

        self.reload_if_needed()
        self.refresh_devices()
        self.last_scan = time.monotonic()

        try:
            while self.running:
                self.reload_if_needed()
                now = time.monotonic()
                if now - self.last_scan >= 1.0:
                    self.refresh_devices()
                    self.last_scan = now
                try:
                    events = self.selector.select(timeout=0.5)
                except InterruptedError:
                    continue
                for key, _ in events:
                    path = key.data
                    self._read_device(key.fd, path)
        finally:
            for path in list(self.devices):
                self._close_device(path)
            self.selector.close()
        return 0


def main() -> int:
    return ShortcutDaemon().run()


if __name__ == "__main__":
    raise SystemExit(main())
