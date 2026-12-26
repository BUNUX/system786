#!/usr/bin/env python3
"""system786-monitor — terminal sistem monitoru (yalnız Python standart kitabxanası).

Veb texnologiyaları yoxdur: JS/HTML/CSS istifadə olunmur. Məlumat birbaşa
/proc və /sys fayllarından oxunur, interfeys curses ilə çəkilir.

İstifadə:
    system786-monitor              # interaktiv TUI (q ilə çıxış)
    system786-monitor --once       # bir kadr çap edib çıxır
    system786-monitor --interval 2 # yenilənmə aralığı (saniyə)
"""

import argparse
import curses
import os
import shutil
import socket
import time

CLK_TCK = os.sysconf(os.sysconf_names["SC_CLK_TCK"])
PAGE_SIZE = os.sysconf("SC_PAGE_SIZE")

C_TITLE = 1
C_LABEL = 2
C_GREEN = 3
C_YELLOW = 4
C_RED = 5
C_DIM = 6
C_CYAN = 7


def read_text(path):
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    except OSError:
        return ""


def cpu_times():
    """Ümumi və nüvə üzrə (idle, total) cütlüklərini qaytarır."""
    lines = read_text("/proc/stat").splitlines()
    total = None
    cores = []
    for line in lines:
        if not line.startswith("cpu"):
            continue
        parts = line.split()
        values = [int(x) for x in parts[1:]]
        idle = values[3] + (values[4] if len(values) > 4 else 0)
        t = sum(values)
        if parts[0] == "cpu":
            total = (idle, t)
        else:
            cores.append((idle, t))
    return total, cores


def cpu_percent(prev, cur):
    if prev is None or cur is None:
        return 0.0
    di = cur[0] - prev[0]
    dt = cur[1] - prev[1]
    if dt <= 0:
        return 0.0
    return max(0.0, min(100.0, (1.0 - di / dt) * 100.0))


def meminfo():
    info = {}
    for line in read_text("/proc/meminfo").splitlines():
        key, _, rest = line.partition(":")
        parts = rest.split()
        if parts:
            info[key] = int(parts[0])  # kB
    return info


def loadavg():
    parts = read_text("/proc/loadavg").split()
    return tuple(parts[:3]) if len(parts) >= 3 else ("0", "0", "0")


def uptime_seconds():
    try:
        return float(read_text("/proc/uptime").split()[0])
    except (IndexError, ValueError):
        return 0.0


def fmt_uptime(seconds):
    seconds = int(seconds)
    d, rem = divmod(seconds, 86400)
    h, rem = divmod(rem, 3600)
    m, s = divmod(rem, 60)
    if d:
        return f"{d}g {h:02d}s {m:02d}d"
    return f"{h:02d}:{m:02d}:{s:02d}"


def network_counters():
    rx = tx = 0
    for line in read_text("/proc/net/dev").splitlines()[2:]:
        if ":" not in line:
            continue
        name, _, data = line.partition(":")
        if name.strip() == "lo":
            continue
        cols = data.split()
        if len(cols) >= 9:
            rx += int(cols[0])
            tx += int(cols[8])
    return rx, tx


def fmt_bytes(n, per_sec=False):
    suffix = "/s" if per_sec else ""
    n = float(n)
    for unit in ("B", "KiB", "MiB", "GiB", "TiB"):
        if abs(n) < 1024.0 or unit == "TiB":
            if unit == "B":
                return f"{n:.0f} {unit}{suffix}"
            return f"{n:.1f} {unit}{suffix}"
        n /= 1024.0
    return f"{n:.1f} TiB{suffix}"


def disk_usage():
    mounts = []
    seen = set()
    for target in ("/", "/home", "/tmp", "/boot"):
        if not os.path.isdir(target):
            continue
        try:
            st = os.statvfs(target)
        except OSError:
            continue
        st_dev = os.stat(target).st_dev
        if st_dev in seen:
            continue
        seen.add(st_dev)
        total = st.f_blocks * st.f_frsize
        free = st.f_bavail * st.f_frsize
        if total <= 0:
            continue
        mounts.append((target, total - free, total))
    return mounts


def processes(prev_proc, prev_total):
    """CPU% və RSS üzrə ən aktiv prosesləri qaytarır."""
    total_proc = 0
    procs = []
    page = PAGE_SIZE
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        pid = int(entry)
        stat = read_text(f"/proc/{pid}/stat")
        if not stat:
            continue
        rparen = stat.rfind(")")
        lparen = stat.find("(")
        if rparen < 0 or lparen < 0:
            continue
        comm = stat[lparen + 1:rparen]
        fields = stat[rparen + 2:].split()
        if len(fields) < 22:
            continue
        try:
            utime = int(fields[11])
            stime = int(fields[12])
            rss_pages = int(fields[21])
        except ValueError:
            continue
        ticks = utime + stime
        total_proc += ticks
        prev_ticks = prev_proc.get(pid, ticks)
        prev_total = prev_total or total_proc - 1
        d_ticks = max(0, ticks - prev_ticks)
        d_total = max(1, total_proc - prev_total)
        cpu = 100.0 * d_ticks / max(1, d_total) * (os.cpu_count() or 1)
        rss = rss_pages * page
        procs.append((cpu, rss, pid, comm))
    procs.sort(key=lambda p: (p[0], p[1]), reverse=True)
    return procs, total_proc


def bar(percent, width, pair):
    percent = max(0.0, min(100.0, percent))
    filled = int(round(percent / 100.0 * width))
    color = C_GREEN if percent < 60 else (C_YELLOW if percent < 85 else C_RED)
    # başlanğıc/bitiş mötərizələri rəngsiz olsun
    return [(pair, "["), (color, "#" * filled),
            (C_DIM, "." * (width - filled)), (pair, "]")]


class App:
    def __init__(self, once=False):
        self.once = once
        self.prev_cpu = None
        self.prev_cores = None
        now = time.monotonic()
        self.prev_net = network_counters()
        self.prev_net_t = now
        self.prev_total_proc = 0
        self.prev_procs = {}
        self.cpu_pct = 0.0
        self.core_pct = []
        self.rx_rate = 0.0
        self.tx_rate = 0.0
        self.init_sample()

    def init_sample(self):
        # ilk ölçmə üçün qısa gözləmə
        total, cores = cpu_times()
        self.prev_cpu = total
        self.prev_cores = cores
        time.sleep(0.2)
        self.sample()

    def sample(self):
        total, cores = cpu_times()
        self.cpu_pct = cpu_percent(self.prev_cpu, total)
        self.core_pct = [cpu_percent(p, c)
                         for p, c in zip(self.prev_cores or [], cores)]
        self.prev_cpu = total
        self.prev_cores = cores

        now = time.monotonic()
        rx, tx = network_counters()
        dt = max(0.001, now - self.prev_net_t)
        prx, ptx = self.prev_net
        self.rx_rate = max(0, rx - prx) / dt
        self.tx_rate = max(0, tx - ptx) / dt
        self.prev_net = (rx, tx)
        self.prev_net_t = now

        self.procs, total_ticks = processes(
            self.prev_procs, self.prev_total_proc)
        self.prev_procs = {p[2]: 0 for p in self.procs}
        # növbəti kadr üçün cari tick-ləri yadda saxla
        for pid in list(self.prev_procs):
            stat = read_text(f"/proc/{pid}/stat")
            rparen = stat.rfind(")")
            if rparen < 0:
                continue
            fields = stat[rparen + 2:].split()
            if len(fields) > 13:
                try:
                    self.prev_procs[pid] = int(fields[11]) + int(fields[12])
                except ValueError:
                    pass
        self.prev_total_proc = total_ticks

    def snapshot(self):
        return {
            "host": socket.gethostname(),
            "uptime": fmt_uptime(uptime_seconds()),
            "load": loadavg(),
            "cpu": self.cpu_pct,
            "cores": self.core_pct,
            "mem": meminfo(),
            "disks": disk_usage(),
            "rx": self.rx_rate,
            "tx": self.tx_rate,
            "procs": self.procs[:10],
        }


def human_kb(kb):
    return fmt_bytes(kb * 1024)


def add_line(win, y, x, parts, max_x):
    cx = x
    for attr, text in parts:
        if cx >= max_x:
            break
        text = text[: max_x - cx]
        try:
            win.addstr(y, cx, text, attr)
        except curses.error:
            pass
        cx += len(text)


def draw(win, app, interval):
    win.erase()
    max_y, max_x = win.getmaxyx()
    snap = app.snapshot()
    y = 0

    title = f" system786 monitor  |  {snap['host']}  |  uptime {snap['uptime']} "
    add_line(win, y, 0, [(C_TITLE, title.center(max_x)[:max_x])], max_x)
    y += 1
    add_line(win, y, 1, [
        (C_LABEL, "CPU  "),
        *bar(snap["cpu"], max(8, min(30, max_x - 30)), C_LABEL),
        (C_CYAN, f" {snap['cpu']:5.1f}%"),
        (C_DIM, f"  load {snap['load'][0]} {snap['load'][1]} {snap['load'][2]}"),
    ], max_x)
    y += 1

    cores = snap["cores"]
    if cores and y < max_y - 2:
        # nüvələri maksimum 2 sütunda göstər
        per_col = (len(cores) + 1) // 2 if max_x >= 72 else len(cores)
        col_width = max_x // 2 if max_x >= 72 else max_x
        for i, pct in enumerate(cores):
            col = i // per_col if max_x >= 72 else 0
            row = y + (i % per_col if max_x >= 72 else i)
            if row >= max_y - 1:
                break
            bw = max(6, col_width - 14)
            add_line(win, row, col * col_width, [
                (C_LABEL, f"c{i:<2} "),
                *bar(pct, bw, C_LABEL),
                (C_DIM, f" {pct:4.0f}%"),
            ], max_x)
        y += per_col if max_x >= 72 else min(len(cores), max_y - y - 1)
    if y >= max_y:
        return

    mem = snap["mem"]
    mt = mem.get("MemTotal", 0)
    ma = mem.get("MemAvailable", mem.get("MemFree", 0))
    mu = max(0, mt - ma)
    mp = 100.0 * mu / mt if mt else 0.0
    add_line(win, y, 1, [
        (C_LABEL, "MEM  "),
        *bar(mp, max(8, min(30, max_x - 40)), C_LABEL),
        (C_CYAN, f" {human_kb(mu)} / {human_kb(mt)}"),
    ], max_x)
    y += 1

    swt = mem.get("SwapTotal", 0)
    swf = mem.get("SwapFree", 0)
    if swt > 0 and y < max_y:
        swu = swt - swf
        add_line(win, y, 1, [
            (C_LABEL, "SWAP "),
            *bar(100.0 * swu / swt, max(8, min(30, max_x - 40)), C_LABEL),
            (C_DIM, f" {human_kb(swu)} / {human_kb(swt)}"),
        ], max_x)
        y += 1

    add_line(win, y, 1, [
        (C_LABEL, "NET  "),
        (C_GREEN, f"▼ {fmt_bytes(snap['rx'], True):>12}"),
        (C_DIM, "   "),
        (C_YELLOW, f"▲ {fmt_bytes(snap['tx'], True):>12}"),
    ], max_x)
    y += 1

    if y < max_y:
        add_line(win, y, 1, [(C_LABEL, "DISK")], max_x)
        y += 1
        for target, used, total in snap["disks"]:
            if y >= max_y:
                break
            pct = 100.0 * used / total if total else 0.0
            add_line(win, y, 1, [
                (C_LABEL, f"{target:<6}"),
                *bar(pct, max(8, min(30, max_x - 40)), C_LABEL),
                (C_DIM, f" {fmt_bytes(used)} / {fmt_bytes(total)}"),
            ], max_x)
            y += 1

    y += 1
    if y < max_y:
        add_line(win, y, 1, [(C_TITLE, "PID      CPU%     RSS  COMMAND")], max_x)
        y += 1
    for cpu, rss, pid, comm in snap["procs"]:
        if y >= max_y - 1:
            break
        cpu_attr = C_RED if cpu > 50 else (C_YELLOW if cpu > 10 else C_GREEN)
        add_line(win, y, 2, [
            (C_DIM, f"{pid:>6}  "),
            (cpu_attr, f"{cpu:5.1f}  "),
            (C_CYAN, f"{fmt_bytes(rss):>9}  "),
            (C_LABEL, comm[: max(1, max_x - 32)]),
        ], max_x)
        y += 1

    footer = f" q: çıxış  +/-: interval ({interval:g}s)  system786 "
    if max_y > 0:
        add_line(win, max_y - 1, 0, [(C_DIM, footer[:max_x])], max_x)
    win.refresh()


def print_once(app):
    snap = app.snapshot()
    print(f"system786 monitor — {snap['host']}")
    print(f"uptime: {snap['uptime']}   load: {' '.join(snap['load'])}")
    print(f"CPU: {snap['cpu']:.1f}%")
    for i, pct in enumerate(snap["cores"]):
        print(f"  c{i}: {pct:.1f}%")
    mem = snap["mem"]
    mt = mem.get("MemTotal", 0)
    ma = mem.get("MemAvailable", mem.get("MemFree", 0))
    print(f"MEM: {human_kb(mt - ma)} / {human_kb(mt)}")
    print(f"NET: rx {fmt_bytes(snap['rx'], True)}  tx {fmt_bytes(snap['tx'], True)}")
    for target, used, total in snap["disks"]:
        pct = 100.0 * used / total if total else 0.0
        print(f"DISK {target}: {fmt_bytes(used)} / {fmt_bytes(total)} ({pct:.0f}%)")
    print("TOP:")
    for cpu, rss, pid, comm in snap["procs"]:
        print(f"  {pid:>6} {cpu:5.1f}% {fmt_bytes(rss):>10} {comm}")


def main():
    parser = argparse.ArgumentParser(description="system786 terminal monitoru")
    parser.add_argument("--once", action="store_true",
                        help="bir kadr çap edib çıx")
    parser.add_argument("--interval", type=float, default=1.0,
                        help="yenilənmə aralığı, saniyə (default: 1)")
    args = parser.parse_args()
    if args.interval < 0.2:
        args.interval = 0.2
    app = App()
    if args.once or not os.isatty(1):
        print_once(app)
        return

    def run(stdscr):
        curses.curs_set(0)
        stdscr.nodelay(True)
        stdscr.timeout(-1)
        curses.start_color()
        curses.use_default_colors()
        curses.init_pair(C_TITLE, curses.COLOR_BLACK, curses.COLOR_CYAN)
        curses.init_pair(C_LABEL, curses.COLOR_WHITE, -1)
        curses.init_pair(C_GREEN, curses.COLOR_GREEN, -1)
        curses.init_pair(C_YELLOW, curses.COLOR_YELLOW, -1)
        curses.init_pair(C_RED, curses.COLOR_RED, -1)
        curses.init_pair(C_DIM, curses.COLOR_BLUE, -1)
        curses.init_pair(C_CYAN, curses.COLOR_CYAN, -1)
        interval = args.interval
        last = 0.0
        while True:
            now = time.monotonic()
            if now - last >= interval:
                app.sample()
                draw(stdscr, app, interval)
                last = now
            stdscr.timeout(100)
            try:
                key = stdscr.getch()
            except KeyboardInterrupt:
                key = ord("q")
            if key in (ord("q"), ord("Q"), 27):
                break
            if key in (ord("+"), ord("=")):
                interval = max(0.2, interval - 0.2)
                last = 0.0
            elif key in (ord("-"), ord("_")):
                interval = min(10.0, interval + 0.2)
                last = 0.0

    try:
        curses.wrapper(run)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
