#!/usr/bin/env python3
"""Unified X11 idle manager for i3:
- At 5 min (300s) idle: show fullscreen clock (`idle-clock.py`) unless locked or inhibited.
- At 1 hr (3600s) idle: dismiss clock, lock screen (`i3lock`), turn off display (DPMS),
  and suspend — unless a `systemd-inhibit` lock or active terminal script is running.
"""

import ctypes
import fcntl
import json
import os
import signal
import subprocess
import sys
import time

CLOCK_SECONDS = 300
SUSPEND_SECONDS = 3600

CLOCK_SCRIPT = os.path.expanduser("~/.config/i3/scripts/idle-clock.py")
UID_STR = str(os.getuid())
LOCKFILE_PATH = f"/run/user/{UID_STR}/idle-suspend.lock"

SHELLS = {"bash", "zsh", "fish", "sh", "dash", "ksh", "tcsh", "csh"}
INTERACTIVE_TUIS = {
    "vi", "vim", "nvim", "nano", "emacs", "less", "more", "most", "pager",
    "man", "bat", "htop", "btop", "top", "tmux", "screen", "watch",
    "journalctl", "ps", "ssh", "mosh-client", "fzf", "ranger", "yazi", "lf",
    "mc", "mutt", "neomutt", "lazygit", "tig", "ncdu",
}


class XScreenSaverInfo(ctypes.Structure):
    _fields_ = [
        ("window", ctypes.c_ulong),
        ("state", ctypes.c_int),
        ("kind", ctypes.c_int),
        ("til_or_since", ctypes.c_ulong),
        ("idle", ctypes.c_ulong),
        ("eventMask", ctypes.c_ulong),
    ]


def acquire_single_instance():
    fh = open(LOCKFILE_PATH, "w")
    try:
        fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)
    fh.write(str(os.getpid()))
    fh.flush()
    return fh


def is_systemd_inhibited() -> bool:
    """True if any 'block' inhibitor covers idle or sleep (e.g. video players, nosleep)."""
    try:
        out = subprocess.run(
            [
                "busctl", "--system", "call", "org.freedesktop.login1",
                "/org/freedesktop/login1", "org.freedesktop.login1.Manager",
                "ListInhibitors", "--json=short",
            ],
            capture_output=True, text=True, timeout=10,
        ).stdout
        items = json.loads(out)["data"][0]
    except Exception:
        return False
    return any(
        mode == "block" and ({"idle", "sleep"} & set(what.split(":")))
        for what, _who, _why, mode, _uid, _pid in items
    )


def _shell_running_script(pid: str) -> bool:
    """True if a foreground shell process has a script argument in its cmdline."""
    try:
        with open(f"/proc/{pid}/cmdline", "rb") as f:
            args = [a.decode("utf-8", errors="ignore") for a in f.read().split(b"\0") if a]
    except OSError:
        return False
    skip_next = False
    for a in args[1:]:
        if skip_next:
            skip_next = False
            continue
        if a in {"--rcfile", "--init-file", "-o", "+o"}:
            skip_next = True
            continue
        if a.startswith("--rcfile=") or a.startswith("--init-file="):
            continue
        if not a.startswith("-"):
            return True
    return False


def is_script_running() -> bool:
    """True if any terminal (pts/*) has an active non-interactive foreground command."""
    try:
        out = subprocess.run(
            ["ps", "-u", UID_STR, "-o", "pid=,pgid=,tpgid=,tty=,comm="],
            capture_output=True, text=True, timeout=5,
        ).stdout
    except Exception:
        return False

    for line in out.splitlines():
        parts = line.split(None, 4)
        if len(parts) < 5:
            continue
        pid, pgid, tpgid, tty, comm = parts
        if not tty.startswith("pts/") or pgid != tpgid:
            continue
        if comm in INTERACTIVE_TUIS:
            continue
        if comm in SHELLS:
            if _shell_running_script(pid):
                return True
            continue
        return True
    return False


def is_locked() -> bool:
    return subprocess.run(
        ["pgrep", "-xu", UID_STR, "i3lock"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    ).returncode == 0


def stop_clock(proc: subprocess.Popen | None) -> None:
    if proc is not None and proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            proc.kill()


def lock_and_dpms_off() -> None:
    if not is_locked():
        subprocess.run(["loginctl", "lock-session"])
        deadline = time.monotonic() + 3.0
        while time.monotonic() < deadline and not is_locked():
            time.sleep(0.1)
    subprocess.run(["xset", "dpms", "force", "off"])


def main() -> None:
    _lock_fh = acquire_single_instance()

    x11 = ctypes.cdll.LoadLibrary("libX11.so.6")
    xss = ctypes.cdll.LoadLibrary("libXss.so.1")
    x11.XOpenDisplay.restype = ctypes.c_void_p
    xss.XScreenSaverAllocInfo.restype = ctypes.POINTER(XScreenSaverInfo)

    dpy = x11.XOpenDisplay(None)
    if not dpy:
        sys.exit(1)
    root = x11.XDefaultRootWindow(ctypes.c_void_p(dpy))
    info = xss.XScreenSaverAllocInfo()

    clock_proc: subprocess.Popen | None = None
    locked_for_idle = False
    suspended_for_idle = False
    prev_wall = time.time()
    prev_mono = time.monotonic()

    def handle_exit(_signum, _frame):
        stop_clock(clock_proc)
        sys.exit(0)

    signal.signal(signal.SIGTERM, handle_exit)
    signal.signal(signal.SIGINT, handle_exit)

    while True:
        now_wall = time.time()
        now_mono = time.monotonic()
        # Detect external suspend/resume so we don't immediately re-suspend on wake.
        if (now_wall - prev_wall) - (now_mono - prev_mono) > 15:
            suspended_for_idle = True
        prev_wall, prev_mono = now_wall, now_mono

        xss.XScreenSaverQueryInfo(ctypes.c_void_p(dpy), root, info)
        idle = info.contents.idle / 1000.0

        if clock_proc is not None and clock_proc.poll() is not None:
            clock_proc = None

        if idle < CLOCK_SECONDS:
            stop_clock(clock_proc)
            clock_proc = None
            locked_for_idle = False
            suspended_for_idle = False
            sleep_for = min(15.0, max(1.0, CLOCK_SECONDS - idle))

        elif idle < SUSPEND_SECONDS:
            suspended_for_idle = False
            if is_locked() or is_systemd_inhibited():
                stop_clock(clock_proc)
                clock_proc = None
            elif clock_proc is None:
                clock_proc = subprocess.Popen(["python3", CLOCK_SCRIPT])
            sleep_for = 1.0 if clock_proc is not None else min(15.0, SUSPEND_SECONDS - idle)

        else:
            stop_clock(clock_proc)
            clock_proc = None
            if is_systemd_inhibited():
                sleep_for = 30.0
            else:
                if not locked_for_idle:
                    lock_and_dpms_off()
                    locked_for_idle = True
                if not suspended_for_idle:
                    if is_script_running():
                        sleep_for = 30.0
                    else:
                        suspended_for_idle = True
                        subprocess.run(["systemctl", "suspend"])
                        sleep_for = 5.0
                else:
                    sleep_for = 30.0

        time.sleep(sleep_for)


if __name__ == "__main__":
    main()
