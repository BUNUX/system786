#!/usr/bin/env python3
"""Shared helpers for the system786 dock and shortcut settings.

Only the Python standard library is used here so the module can also be
imported by the test-suite without a graphical session.
"""

from __future__ import annotations

import dataclasses
import os
import re
import shlex
import shutil
import stat
import subprocess
from pathlib import Path

APP_ID = "system786"

DEFAULT_DOCK_TARGETS = [
    "apt%firefox",
    "apt%cosmic-files",
    "apt%cosmic-term",
    "apt%cosmic-edit",
    "apt%cosmic-store",
    "apt%cosmic-settings",
    "apt%system786-shortcuts",
]


# ---------------------------------------------------------------------------
# Paths and configuration files
# ---------------------------------------------------------------------------

def etc_dir() -> Path:
    override = os.environ.get("SYSTEM786_ETC_DIR")
    return Path(override) if override else Path("/etc/system786")


def user_config_dir() -> Path:
    override = os.environ.get("SYSTEM786_CONFIG_DIR")
    if override:
        return Path(override)
    base = os.environ.get("XDG_CONFIG_HOME")
    if base:
        return Path(base) / APP_ID
    return Path.home() / ".config" / APP_ID


def dock_config_path() -> Path:
    return user_config_dir() / "dock.conf"


def default_dock_config_path() -> Path:
    return etc_dir() / "dock.conf"


def shortcuts_config_path() -> Path:
    return user_config_dir() / "shortcuts.conf"


def default_shortcuts_config_path() -> Path:
    return etc_dir() / "shortcuts.conf"


def _atomic_write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_name(f".{path.name}.tmp-{os.getpid()}")
    try:
        tmp.write_text(text, encoding="utf-8")
        os.replace(tmp, path)
    finally:
        try:
            tmp.unlink()
        except FileNotFoundError:
            pass


def _nonempty_config_lines(path: Path) -> list[str]:
    lines: list[str] = []
    try:
        raw_lines = path.read_text(encoding="utf-8").splitlines()
    except OSError:
        return lines
    for raw in raw_lines:
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        lines.append(line)
    return lines


def load_dock_targets() -> list[str]:
    """Return raw dock targets, preferring the user's saved order."""
    user_path = dock_config_path()
    if user_path.is_file():
        return _nonempty_config_lines(user_path)
    default_path = default_dock_config_path()
    if default_path.is_file():
        targets = _nonempty_config_lines(default_path)
        if targets:
            return targets
    return list(DEFAULT_DOCK_TARGETS)


def save_dock_targets(targets: list[str]) -> None:
    clean = [t.strip() for t in targets if t and t.strip()]
    text = "# system786 dock: bir sətirdə bir tətbiq (sürüşdürmə sırası burada saxlanılır)\n"
    if clean:
        text += "\n".join(clean) + "\n"
    _atomic_write(dock_config_path(), text)


# ---------------------------------------------------------------------------
# Target specifications: apt%app, flatpak%app, ~/path/app.AppImage
# ---------------------------------------------------------------------------

class TargetError(ValueError):
    pass


_INTERPRETERS = {"sh", "bash", "dash", "zsh", "env"}
_SHELL_INTERPRETERS = {"sh", "bash", "dash", "zsh"}
_PYTHON_RE = re.compile(r"^python(?:\d+(?:\.\d+)*)?(?:-dbg)?$")


def _is_python_interpreter(base: str) -> bool:
    return bool(_PYTHON_RE.match(base))


def _is_interpreter_name(name: str) -> bool:
    base = os.path.basename(name).lower()
    return base in _INTERPRETERS or _is_python_interpreter(base)


def _env_command_index(argv: list[str]) -> int | None:
    index = 1
    while index < len(argv):
        arg = argv[index]
        if arg == "--":
            index += 1
            break
        if arg in ("-u", "--unset", "-C", "--chdir", "-S",
                   "--split-string", "-a", "--argv0"):
            index += 2
            continue
        if arg.startswith("-"):
            index += 1
            continue
        if "=" in arg and "/" not in arg and not arg.startswith("="):
            index += 1
            continue
        break
    return index if index < len(argv) else None


def _interpreter_target(base: str, argv: list[str]) -> str | None:
    """Return the script/command argument of an interpreter invocation."""
    if len(argv) < 2:
        return None
    if base in _SHELL_INTERPRETERS:
        for arg in argv[1:]:
            if arg == "--":
                continue
            if arg.startswith("-") and len(arg) > 1:
                if "c" in arg[1:]:
                    return None
                continue
            return arg
        return None
    if _is_python_interpreter(base):
        args = argv[1:]
        index = 0
        while index < len(args):
            arg = args[index]
            if arg in ("-m", "-c") or (arg.startswith("-c") and len(arg) > 2):
                return None
            if arg in ("-W", "-X", "-Q") and index + 1 < len(args):
                index += 2
                continue
            if arg.startswith("-"):
                index += 1
                continue
            return arg
        return None
    if base == "env":
        index = _env_command_index(argv)
        return argv[index] if index is not None else None
    return None


def _executable_names_from_argv(argv: list[str]) -> set[str]:
    names: set[str] = set()
    if not argv:
        return names
    base = os.path.basename(argv[0]).lower()
    if base:
        names.add(base)
    if base == "env":
        index = _env_command_index(argv)
        if index is not None:
            names.update(_executable_names_from_argv(argv[index:]))
        return names
    if _is_interpreter_name(base):
        script = _interpreter_target(base, argv)
        if script:
            script_base = os.path.basename(script).lower()
            if script_base:
                names.add(script_base)
    return names


@dataclasses.dataclass(frozen=True)
class Target:
    raw: str
    kind: str  # "apt", "flatpak" or "path"
    value: str


def parse_target(spec: str) -> Target:
    raw = spec.strip()
    if not raw:
        raise TargetError("hədəf boşdur")
    # Paths are checked first so a literal '%' in a filename is not mistaken
    # for an apt%/flatpak% provider prefix.
    if (
        raw.startswith(("~", "/", "./", "../"))
        or raw.lower().endswith(".appimage")
    ):
        return Target(raw, "path", os.path.expanduser(raw))
    if "%" in raw:
        provider, value = raw.split("%", 1)
        provider = provider.strip().lower()
        value = value.strip()
        if not value:
            raise TargetError(f"'{raw}' üçün tətbiq adı boşdur")
        if provider == "apt":
            return Target(raw, "apt", value)
        if provider == "flatpak":
            return Target(raw, "flatpak", value)
        raise TargetError(
            f"naməlum provayder '{provider}%' (apt% və ya flatpak% istifadə edin)"
        )
    if "/" in raw:
        return Target(raw, "path", os.path.expanduser(raw))
    # A bare desktop id / command name is treated like apt%<name>.
    return Target(raw, "apt", raw)


@dataclasses.dataclass
class DesktopEntry:
    desktop_id: str
    path: Path
    name: str
    icon: str
    exec_raw: str
    terminal: bool = False
    cwd: str | None = None
    try_exec: str | None = None
    no_display: bool = False
    hidden: bool = False
    flatpak: bool = False


@dataclasses.dataclass
class ResolvedTarget:
    target: Target
    name: str
    icon: str
    argv: list[str]
    cwd: str | None = None
    desktop_id: str | None = None
    aliases: frozenset[str] = frozenset()
    flatpak_id: str | None = None
    error: str | None = None


def _xdg_data_dirs() -> list[Path]:
    base = os.environ.get("XDG_DATA_HOME")
    data_home = Path(base) if base else Path.home() / ".local" / "share"
    system = os.environ.get(
        "XDG_DATA_DIRS", "/usr/local/share:/usr/share"
    ).split(":")
    return [data_home] + [Path(p) for p in system if p]


def _desktop_dirs(flatpak: bool) -> list[Path]:
    if flatpak:
        base = os.environ.get("XDG_DATA_HOME")
        data_home = Path(base) if base else Path.home() / ".local" / "share"
        roots = [
            data_home / "flatpak" / "exports" / "share",
            Path("/var/lib/flatpak/exports/share"),
        ]
    else:
        roots = _xdg_data_dirs()
    return [root / "applications" for root in roots]


def _unescape_desktop(value: str) -> str:
    replacements = {"s": " ", "n": "\n", "t": "\t", "r": "\r", "\\": "\\"}
    return re.sub(r"\\([sntr\\])", lambda match: replacements[match.group(1)], value)


def read_desktop_entry(path: Path, flatpak: bool = False) -> DesktopEntry | None:
    in_section = False
    values: dict[str, str] = {}
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("[") and line.endswith("]"):
            if line == "[Desktop Entry]":
                in_section = True
                continue
            if in_section:
                break
            in_section = False
            continue
        if not in_section or "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        if key in {
            "Name", "Name[en]", "Exec", "Icon", "Terminal", "Path",
            "TryExec", "NoDisplay", "Hidden", "Type",
        }:
            values[key] = _unescape_desktop(value.strip())

    entry_type = values.get("Type", "Application")
    if entry_type != "Application":
        return None
    if values.get("Hidden", "false").lower() == "true":
        return None
    name = values.get("Name") or values.get("Name[en]") or path.stem
    icon = values.get("Icon") or "application-x-executable"
    exec_raw = values.get("Exec", "")
    if not exec_raw:
        return None
    return DesktopEntry(
        desktop_id=path.stem,
        path=path,
        name=name,
        icon=icon,
        exec_raw=exec_raw,
        terminal=values.get("Terminal", "false").lower() == "true",
        cwd=values.get("Path") or None,
        try_exec=values.get("TryExec") or None,
        no_display=values.get("NoDisplay", "false").lower() == "true",
        flatpak=flatpak,
    )


def load_desktop_entries(flatpak: bool = False) -> list[DesktopEntry]:
    entries: list[DesktopEntry] = []
    seen: set[str] = set()
    for directory in _desktop_dirs(flatpak):
        try:
            files = sorted(directory.glob("*.desktop"))
        except OSError:
            continue
        for path in files:
            if path.name in seen:
                continue
            entry = read_desktop_entry(path, flatpak=flatpak)
            if entry is None:
                continue
            seen.add(path.name)
            entries.append(entry)
    return entries


def parse_desktop_exec(exec_raw: str, entry_name: str = "", icon: str = "") -> list[str]:
    try:
        tokens = shlex.split(exec_raw)
    except ValueError:
        tokens = exec_raw.split()
    out: list[str] = []
    dropped_codes = set("fFuUdDnNvmki")

    def expand_field_code(match: re.Match[str]) -> str:
        code = match.group(1)
        if code == "%":
            return "%"
        if code == "c":
            return entry_name
        if code in dropped_codes:
            return ""
        return match.group(0)

    for token in tokens:
        # --icon is only a launcher hint; drop the whole option.
        if token.startswith("--icon=%"):
            continue
        token = re.sub(r"%(.)", expand_field_code, token)
        if token == "":
            continue
        out.append(token)
    # Drop harmless env/assignment prefixes that are not the executable.
    while len(out) > 1:
        if os.path.basename(out[0]).lower() == "env":
            index = _env_command_index(out)
            if index is None:
                break
            out = out[index:]
            continue
        if re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", out[0]):
            out.pop(0)
            continue
        break
    if out and out[0].startswith("~"):
        out[0] = os.path.expanduser(out[0])
    return out


def _normalize_match(value: str) -> str:
    return re.sub(r"[\W_]+", "", value.lower(), flags=re.UNICODE)


def _entry_score(entry: DesktopEntry, token: str) -> int:
    raw_token = token.strip().lower()
    variants = [raw_token]
    if raw_token.endswith(".desktop") and len(raw_token) > 8:
        variants.append(raw_token[:-8])
    desktop_l = entry.desktop_id.lower()
    last_component = desktop_l.rsplit(".", 1)[-1]
    name_l = entry.name.lower()
    args = parse_desktop_exec(entry.exec_raw, entry.name, entry.icon)
    exe_base = os.path.basename(args[0]).lower() if args else ""

    score = 0
    for token_l in variants:
        norm = _normalize_match(token_l)
        if desktop_l == token_l:
            score = max(score, 100)
        if _normalize_match(desktop_l) == norm:
            score = max(score, 95)
        if last_component == token_l:
            score = max(score, 90)
        if _normalize_match(last_component) == norm:
            score = max(score, 88)
        if name_l == token_l or _normalize_match(name_l) == norm:
            score = max(score, 85)
        if exe_base and (exe_base == token_l or _normalize_match(exe_base) == norm):
            score = max(score, 82)
        # Friendly prefixes: cosmic-term -> "COSMIC Terminal", etc.
        if norm and len(norm) >= 3 and (
            _normalize_match(name_l).startswith(norm)
            or _normalize_match(last_component).startswith(norm)
        ):
            score = max(score, 60)
    if entry.no_display and score > 0:
        score -= 5
    return score


def _match_desktop_entry(token: str, flatpak: bool) -> DesktopEntry | None:
    best: tuple[int, int, DesktopEntry] | None = None
    for index, entry in enumerate(load_desktop_entries(flatpak=flatpak)):
        if entry.try_exec and shutil.which(entry.try_exec) is None:
            continue
        score = _entry_score(entry, token)
        if score <= 0:
            continue
        candidate = (score, -index, entry)
        if best is None or candidate[:2] > best[:2]:
            best = candidate
    return best[2] if best else None


def _extract_aliases(argv: list[str], desktop_id: str | None, name: str) -> set[str]:
    aliases: set[str] = set()
    if argv:
        base = os.path.basename(argv[0]).lower()
        names = _executable_names_from_argv(argv)
        for candidate in names:
            if not candidate:
                continue
            if _is_interpreter_name(candidate):
                # Do not alias interpreters (any Python/sh process would look
                # like the app); only a direct interpreter target counts.
                if not (len(argv) == 1 and candidate == base):
                    continue
            aliases.add(candidate)
            for ext in (".appimage", ".appdir", ".bin", ".sh", ".py"):
                if candidate.endswith(ext) and len(candidate) > len(ext):
                    aliases.add(candidate[: -len(ext)])
    if desktop_id:
        aliases.add(desktop_id.lower())
        aliases.add(desktop_id.lower().rsplit(".", 1)[-1])
    if name:
        aliases.add(name.lower())
    return {alias for alias in aliases if alias}


def _resolve_desktop_entry(entry: DesktopEntry, target: Target) -> ResolvedTarget:
    base_argv = parse_desktop_exec(entry.exec_raw, entry.name, entry.icon)
    if not base_argv:
        raise TargetError(f"'{target.raw}' üçün Exec əmri boşdur")
    argv = list(base_argv)
    if entry.terminal and shutil.which("cosmic-term"):
        argv = ["cosmic-term", "-e"] + argv
    # Aliases describe the application, not the terminal emulator wrapper
    # used to host terminal-only apps.
    aliases = _extract_aliases(base_argv, entry.desktop_id, entry.name)
    flatpak_id = None
    if target.kind == "flatpak" or entry.flatpak:
        flatpak_id = entry.desktop_id
        if not entry.flatpak or target.kind == "flatpak":
            argv = ["flatpak", "run", entry.desktop_id]
        aliases.discard("flatpak")
        aliases.add(entry.desktop_id.lower())
        aliases.add(entry.desktop_id.lower().rsplit(".", 1)[-1])
        if len(argv) > 3 and argv[0] == "flatpak":
            aliases.add(argv[-1].lower())
    return ResolvedTarget(
        target=target,
        name=entry.name,
        icon=entry.icon,
        argv=argv,
        cwd=entry.cwd,
        desktop_id=entry.desktop_id,
        aliases=frozenset(aliases),
        flatpak_id=flatpak_id,
    )


def _flatpak_apps_from_cli() -> list[str]:
    flatpak = shutil.which("flatpak")
    if not flatpak:
        return []
    try:
        result = subprocess.run(
            [flatpak, "list", "--app", "--columns=application"],
            capture_output=True,
            text=True,
            timeout=3,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return []
    if result.returncode != 0:
        return []
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def resolve_target(spec: str | Target) -> ResolvedTarget:
    target = parse_target(spec) if isinstance(spec, str) else spec
    if target.kind == "path":
        path = Path(target.value).expanduser()
        if not path.exists():
            raise TargetError(f"fayl tapılmadı: {path}")
        if not path.is_file():
            raise TargetError(f"fayl deyil: {path}")
        name = path.stem if path.suffix.lower() == ".appimage" else path.name
        aliases = _extract_aliases([str(path)], None, name)
        return ResolvedTarget(
            target=target,
            name=name,
            icon=re.sub(r"[^a-z0-9_-]", "-", name.lower()) or "application-x-executable",
            argv=[str(path)],
            aliases=frozenset(aliases),
        )

    if target.kind == "flatpak":
        entry = _match_desktop_entry(target.value, flatpak=True)
        if entry is not None:
            resolved = _resolve_desktop_entry(entry, target)
            resolved.argv = ["flatpak", "run", entry.desktop_id]
            return resolved
        flatpak_query = target.value
        if flatpak_query.lower().endswith(".desktop") and len(flatpak_query) > 8:
            flatpak_query = flatpak_query[:-8]
        normalized = _normalize_match(flatpak_query)
        app_ids = _flatpak_apps_from_cli()
        match_id = None
        for app_id in app_ids:
            last = app_id.rsplit(".", 1)[-1]
            if (
                app_id.lower() == flatpak_query.lower()
                or _normalize_match(app_id) == normalized
                or _normalize_match(last) == normalized
            ):
                match_id = app_id
                break
        if match_id is None:
            raise TargetError(
                f"flatpak tətbiqi tapılmadı: {target.value} "
                "(flatpak list --app ilə yoxlayın)"
            )
        last = match_id.rsplit(".", 1)[-1]
        return ResolvedTarget(
            target=target,
            name=match_id,
            icon=match_id,
            argv=["flatpak", "run", match_id],
            desktop_id=f"{match_id}.desktop",
            aliases=frozenset({match_id.lower(), last.lower()}),
            flatpak_id=match_id,
        )

    # apt%<app>: desktop entry from the normal XDG directories, then PATH.
    entry = _match_desktop_entry(target.value, flatpak=False)
    if entry is not None:
        return _resolve_desktop_entry(entry, target)
    executable = shutil.which(target.value)
    if executable:
        aliases = _extract_aliases([executable], None, target.value)
        return ResolvedTarget(
            target=target,
            name=target.value,
            icon="application-x-executable",
            argv=[executable],
            aliases=frozenset(aliases),
        )
    raise TargetError(
        f"tətbiq tapılmadı: {target.value} (.desktop və ya PATH-də yoxdur)"
    )


def launch_resolved(resolved: ResolvedTarget) -> subprocess.Popen:
    argv = list(resolved.argv)
    if not argv:
        raise TargetError("başladılacaq əmr yoxdur")
    if resolved.target.kind == "path":
        path = Path(resolved.target.value).expanduser()
        if not path.exists():
            raise TargetError(f"fayl tapılmadı: {path}")
        try:
            mode = path.stat().st_mode
            if not stat.S_ISREG(mode):
                raise TargetError(f"adi fayl deyil: {path}")
            if not mode & 0o111:
                path.chmod(stat.S_IMODE(mode) | 0o111)
        except OSError as exc:
            raise TargetError(f"'{path}' icra edilə bilmədi: {exc}") from exc
        argv[0] = str(path)
    elif "/" in argv[0]:
        if not os.path.exists(argv[0]):
            raise TargetError(f"icra faylı tapılmadı: {argv[0]}")

    cwd = resolved.cwd
    if cwd and not os.path.isdir(os.path.expanduser(cwd)):
        cwd = None
    if cwd:
        cwd = os.path.expanduser(cwd)
    try:
        return subprocess.Popen(
            argv,
            cwd=cwd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
            close_fds=True,
            env=os.environ.copy(),
        )
    except OSError as exc:
        raise TargetError(f"'{argv[0]}' başladılmadı: {exc}") from exc


def launch_target(spec: str | Target) -> subprocess.Popen:
    return launch_resolved(resolve_target(spec))


# ---------------------------------------------------------------------------
# Process state for dock indicators
# ---------------------------------------------------------------------------

GREEN = "green"
GRAY = "gray"
RED = "red"

_FROZEN_STATES = {"T", "t", "D"}
_DEAD_STATES = {"Z", "X", "x"}


@dataclasses.dataclass
class ProcessInfo:
    pid: int
    comm: str
    argv: list[str]
    state: str


def scan_processes() -> list[ProcessInfo]:
    procs: list[ProcessInfo] = []
    try:
        names = os.listdir("/proc")
    except OSError:
        return procs
    for name in names:
        if not name.isdigit():
            continue
        pid = int(name)
        base = f"/proc/{pid}"
        try:
            with open(f"{base}/comm", "r", encoding="utf-8", errors="replace") as fh:
                comm = fh.read().strip()
        except OSError:
            continue
        try:
            with open(f"{base}/cmdline", "rb") as fh:
                raw = fh.read()
            argv = [
                part.decode("utf-8", "replace")
                for part in raw.split(b"\0")
                if part
            ]
        except OSError:
            argv = []
        state = "?"
        try:
            with open(f"{base}/stat", "r", encoding="utf-8", errors="replace") as fh:
                stat_text = fh.read()
            tail = stat_text.rsplit(")", 1)[-1].strip().split()
            if tail:
                state = tail[0]
        except OSError:
            pass
        procs.append(ProcessInfo(pid=pid, comm=comm, argv=argv, state=state))
    return procs


def _process_exec_names(proc: ProcessInfo) -> set[str]:
    """Return likely application executable names for a process.

    Only argv[0] is used (plus the script path when argv[0] is a script
    interpreter); looking at every argument would let a shell command line
    or an open file path mention an unrelated app name.
    """
    return _executable_names_from_argv(proc.argv)


_FLATPAK_HELPERS = {"flatpak", "bwrap", "flatpak-session-helper"}


def _process_matches(
    proc: ProcessInfo,
    resolved: ResolvedTarget,
    tracked_pids: set[int] | None,
) -> bool:
    if tracked_pids and proc.pid in tracked_pids:
        return True
    comm_l = proc.comm.lower()
    aliases = resolved.aliases
    # Linux truncates /proc/pid/comm to 15 bytes, so compare against the
    # same prefix as well (long app/desktop names otherwise never match).
    if any(comm_l == alias or alias[:15] == comm_l for alias in aliases):
        return True
    if _process_exec_names(proc) & aliases:
        return True
    # Flatpak/bwrap helpers keep the application id as an exact argument.
    # Restrict this to the helpers themselves: an unrelated program that
    # merely receives an app id or desktop name as an argument (an editor,
    # `flatpak list`, a shell command line, ...) must not look like a
    # running application.
    if resolved.flatpak_id:
        first = os.path.basename(proc.argv[0]).lower() if proc.argv else ""
        is_helper = (
            first in _FLATPAK_HELPERS
            or comm_l in _FLATPAK_HELPERS
        )
        if is_helper:
            argv_l = {arg.lower() for arg in proc.argv if arg}
            app_id_l = resolved.flatpak_id.lower()
            if app_id_l.endswith(".desktop"):
                app_id_l = app_id_l[:-8]
            if app_id_l in argv_l or app_id_l.rsplit(".", 1)[-1] in argv_l:
                return True
    return False


def classify_process_states(states: list[str]) -> str:
    if not states:
        return GRAY
    # Zombies/dead processes are no longer running; a launcher that exited
    # cleanly (even before its parent reaped it) must not look frozen.
    states = [state for state in states if state not in _DEAD_STATES]
    if not states:
        return GRAY
    # An explicitly stopped/traced process (SIGSTOP, ptrace, ...) means the
    # app is frozen even if helper/content processes are still sleeping.
    if any(state in {"T", "t"} for state in states):
        return RED
    # Only blocked (D) processes left: the app is stuck in the kernel.
    if all(state in _FROZEN_STATES for state in states):
        return RED
    return GREEN


def app_status(
    resolved: ResolvedTarget | None,
    processes: list[ProcessInfo] | None = None,
    tracked_pids: set[int] | None = None,
) -> str:
    if resolved is None:
        return GRAY
    if processes is None:
        processes = scan_processes()
    own_pid = os.getpid()
    states = [
        proc.state
        for proc in processes
        if proc.pid != own_pid
        and proc.state not in _DEAD_STATES
        and _process_matches(proc, resolved, tracked_pids)
    ]
    return classify_process_states(states)


def reap_children() -> None:
    """Reap exited launcher children so they do not linger as zombies."""
    while True:
        try:
            pid, _status = os.waitpid(-1, os.WNOHANG)
        except InterruptedError:
            continue
        except (ChildProcessError, OSError):
            break
        if pid <= 0:
            break


# ---------------------------------------------------------------------------
# Shortcut parsing and key engine
# ---------------------------------------------------------------------------

class ShortcutParseError(ValueError):
    pass


# Linux evdev key codes (usr/include/linux/input-event-codes.h).
EVDEV_KEYS: dict[str, int] = {
    "escape": 1,
    "1": 2, "2": 3, "3": 4, "4": 5, "5": 6,
    "6": 7, "7": 8, "8": 9, "9": 10, "0": 11,
    "minus": 12, "equal": 13, "backspace": 14, "tab": 15,
    "q": 16, "w": 17, "e": 18, "r": 19, "t": 20,
    "y": 21, "u": 22, "i": 23, "o": 24, "p": 25,
    "bracketleft": 26, "bracketright": 27, "enter": 28, "leftctrl": 29,
    "a": 30, "s": 31, "d": 32, "f": 33, "g": 34,
    "h": 35, "j": 36, "k": 37, "l": 38,
    "semicolon": 39, "apostrophe": 40, "grave": 41, "leftshift": 42,
    "backslash": 43, "z": 44, "x": 45, "c": 46, "v": 47,
    "b": 48, "n": 49, "m": 50, "comma": 51, "period": 52,
    "slash": 53, "rightshift": 54, "kpasterisk": 55, "leftalt": 56,
    "space": 57, "capslock": 58,
    "f1": 59, "f2": 60, "f3": 61, "f4": 62, "f5": 63,
    "f6": 64, "f7": 65, "f8": 66, "f9": 67, "f10": 68,
    "numlock": 69, "scrolllock": 70,
    "f11": 87, "f12": 88,
    "kpenter": 96, "rightctrl": 97, "kpslash": 98, "print": 99,
    "rightalt": 100,
    "home": 102, "up": 103, "pageup": 104, "left": 105,
    "right": 106, "end": 107, "down": 108, "pagedown": 109,
    "insert": 110, "delete": 111,
    "pause": 119, "leftmeta": 125, "rightmeta": 126, "menu": 127,
}

MOD_CODES = {
    29: "ctrl", 97: "ctrl",
    56: "alt", 100: "alt",
    42: "shift", 54: "shift",
    125: "super", 126: "super",
}

CODE_TO_TOKEN = {
    code: token for token, code in EVDEV_KEYS.items() if code not in MOD_CODES
}
CODE_TO_TOKEN.update(MOD_CODES)

MOD_ORDER = ("ctrl", "alt", "shift", "super")

MOD_ALIASES = {
    "ctrl": "ctrl", "control": "ctrl", "ctl": "ctrl",
    "alt": "alt", "option": "alt", "opt": "alt",
    "shift": "shift",
    "super": "super", "meta": "super", "win": "super",
    "logo": "super", "cmd": "super", "command": "super",
}

KEY_ALIASES = {
    "esc": "escape",
    "return": "enter",
    "del": "delete",
    "ins": "insert",
    "pgup": "pageup", "prior": "pageup",
    "pgdn": "pagedown", "pgdown": "pagedown", "next": "pagedown",
    "arrowup": "up", "arrowdown": "down",
    "arrowleft": "left", "arrowright": "right",
    "spacebar": "space", "space": "space",
    "dot": "period", "fullstop": "period",
    "printscreen": "print", "prtsc": "print", "sysrq": "print",
    "caps": "capslock",
    "bracketleft": "bracketleft", "[": "bracketleft",
    "bracketright": "bracketright", "]": "bracketright",
    "semicolon": "semicolon", ";": "semicolon",
    "apostrophe": "apostrophe", "'": "apostrophe",
    "grave": "grave", "`": "grave",
    "minus": "minus", "-": "minus",
    "slash": "slash", "/": "slash",
    "backslash": "backslash", "\\": "backslash",
    "comma": "comma",
}


def _canonical_key_token(token: str) -> str:
    value = token.strip().lower()
    if value in KEY_ALIASES:
        value = KEY_ALIASES[value]
    if value not in EVDEV_KEYS or value in {"leftctrl", "rightctrl", "leftalt",
                                             "rightalt", "leftshift", "rightshift",
                                             "leftmeta", "rightmeta"}:
        raise ShortcutParseError(f"naməlum düymə: '{token.strip()}'")
    return value


def parse_combo(left: str) -> tuple[frozenset[str], tuple[str, ...]]:
    tokens = [part.strip() for part in re.split(r"[+,]", left) if part.strip()]
    if not tokens:
        raise ShortcutParseError("düymə kombinasiyası boşdur")
    modifiers: set[str] = set()
    keys: list[str] = []
    for token in tokens:
        lowered = token.lower()
        if lowered in MOD_ALIASES:
            modifiers.add(MOD_ALIASES[lowered])
            continue
        key = _canonical_key_token(lowered)
        if key in keys:
            raise ShortcutParseError(f"təkrar düymə: '{token}'")
        keys.append(key)
    if not keys:
        raise ShortcutParseError("kombinasiyada ən azı bir əsas düymə olmalıdır")
    return frozenset(modifiers), tuple(keys)


def format_combo(modifiers: frozenset[str], keys: tuple[str, ...]) -> str:
    ordered_mods = [m for m in MOD_ORDER if m in modifiers]
    return ", ".join(ordered_mods + list(keys))


@dataclasses.dataclass(frozen=True)
class Shortcut:
    line_no: int
    modifiers: frozenset[str]
    keys: tuple[str, ...]
    target_text: str
    raw_line: str = ""

    @property
    def combo(self) -> str:
        return format_combo(self.modifiers, self.keys)

    def format_line(self) -> str:
        return f"{self.combo} = {self.target_text}"

    @property
    def identity(self) -> tuple[frozenset[str], frozenset[str]]:
        return (self.modifiers, frozenset(self.keys))


def parse_shortcut_line(line: str, line_no: int = 1) -> Shortcut | None:
    stripped = line.strip()
    if not stripped or stripped.startswith("#"):
        return None
    if "=" not in stripped:
        raise ShortcutParseError("'=' işarəsi yoxdur")
    left, right = stripped.split("=", 1)
    target_text = right.strip()
    if not target_text:
        raise ShortcutParseError("hədəf boşdur")
    parse_target(target_text)
    modifiers, keys = parse_combo(left)
    return Shortcut(
        line_no=line_no,
        modifiers=modifiers,
        keys=keys,
        target_text=target_text,
        raw_line=stripped,
    )


def load_shortcuts(
    path: Path | None = None,
    use_default_fallback: bool = True,
) -> tuple[list[Shortcut], list[tuple[int, str]]]:
    shortcuts: list[Shortcut] = []
    errors: list[tuple[int, str]] = []
    if path is None:
        path = shortcuts_config_path()
        if use_default_fallback and not path.is_file():
            system_default = default_shortcuts_config_path()
            if system_default.is_file():
                path = system_default
    else:
        path = Path(path)
    try:
        lines = path.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeError):
        return shortcuts, errors
    seen: dict[tuple[frozenset[str], frozenset[str]], int] = {}
    for number, line in enumerate(lines, start=1):
        try:
            shortcut = parse_shortcut_line(line, number)
        except (ShortcutParseError, TargetError) as exc:
            if line.strip() and not line.strip().startswith("#"):
                errors.append((number, str(exc)))
            continue
        if shortcut is None:
            continue
        if shortcut.identity in seen:
            errors.append(
                (number, f"'{shortcut.combo}' artıq {seen[shortcut.identity]}-ci sətirdədir")
            )
            continue
        seen[shortcut.identity] = number
        shortcuts.append(shortcut)
    return shortcuts, errors


def save_shortcuts(shortcuts: list[Shortcut], path: Path | None = None) -> None:
    lines = [
        "# system786 qısa yolları",
        "# Nümunələr:",
        "# ctrl, i, o = apt%firefox",
        "# ctrl, i, o = flatpak%firefox",
        "# ctrl, i, o = ~/yol/firefox.AppImage",
    ]
    seen: set[tuple[frozenset[str], frozenset[str]]] = set()
    for shortcut in shortcuts:
        if shortcut.identity in seen:
            continue
        seen.add(shortcut.identity)
        lines.append(shortcut.format_line())
    target_path = Path(path) if path is not None else shortcuts_config_path()
    _atomic_write(target_path, "\n".join(lines) + "\n")


class ShortcutEngine:
    """Tracks pressed evdev keys and emits matching shortcuts."""

    def __init__(self, shortcuts: list[Shortcut]):
        self.shortcuts = list(shortcuts)
        self.pressed: set[int] = set()
        self.fired: set[int] = set()

    def set_shortcuts(self, shortcuts: list[Shortcut]) -> None:
        self.shortcuts = list(shortcuts)
        self.fired.clear()

    def key_event(self, code: int, value: int) -> list[Shortcut]:
        if value == 1:
            self.pressed.add(code)
        elif value == 0:
            self.pressed.discard(code)
        else:
            return []

        active_mods: set[str] = set()
        active_keys: set[str] = set()
        for pressed_code in self.pressed:
            if pressed_code in MOD_CODES:
                active_mods.add(MOD_CODES[pressed_code])
            elif pressed_code in CODE_TO_TOKEN:
                active_keys.add(CODE_TO_TOKEN[pressed_code])
            else:
                active_keys.add(f"#{pressed_code}")

        still_fired: set[int] = set()
        for index in self.fired:
            shortcut = self.shortcuts[index]
            if shortcut.modifiers <= active_mods and set(shortcut.keys) <= active_keys:
                still_fired.add(index)
        self.fired = still_fired

        if value != 1:
            return []

        triggered: list[Shortcut] = []
        for index, shortcut in enumerate(self.shortcuts):
            if index in self.fired:
                continue
            if (
                shortcut.modifiers == active_mods
                and frozenset(shortcut.keys) == active_keys
            ):
                self.fired.add(index)
                triggered.append(shortcut)
        return triggered

    def release_all(self) -> None:
        self.pressed.clear()
        self.fired.clear()
