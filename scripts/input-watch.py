#!/usr/bin/env python3
"""Event-driven X11 input hotplug & resume watcher for i3.

Re-applies pointer/touchpad xinput settings whenever a mouse/touchpad is
connected or the system resumes from sleep, and re-applies XKB layout settings
when an external keyboard is connected — without polling.
"""

import fcntl
import os
import signal
import subprocess
import sys

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("GLibUnix", "2.0")
from gi.repository import Gdk, Gio, GLib, GLibUnix  # noqa: E402

INPUT_SCRIPT = os.path.expanduser("~/.config/i3/scripts/input.sh")
LOCKFILE_PATH = f"/run/user/{os.getuid()}/input-watch.lock"

POINTER_SOURCES = {
    Gdk.InputSource.MOUSE,
    Gdk.InputSource.TOUCHPAD,
    Gdk.InputSource.TRACKPOINT,
}


def acquire_single_instance():
    fh = open(LOCKFILE_PATH, "w", encoding="utf-8")
    try:
        fcntl.flock(fh, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)
    fh.write(str(os.getpid()))
    fh.flush()
    return fh


class InputWatcher:
    """Coalesces Gdk.Seat hotplug and logind resume events into input.sh calls."""

    def __init__(self) -> None:
        self._pending_pointers = False
        self._pending_keyboard = False
        self._timer_id: int | None = None

        display = Gdk.Display.get_default()
        if display is None:
            raise RuntimeError("No X11 display available")

        seat = display.get_default_seat()
        if seat is not None:
            seat.connect("device-added", self._on_device_added)

        self._bus = Gio.bus_get_sync(Gio.BusType.SYSTEM, None)
        self._bus.signal_subscribe(
            "org.freedesktop.login1",
            "org.freedesktop.login1.Manager",
            "PrepareForSleep",
            "/org/freedesktop/login1",
            None,
            Gio.DBusSignalFlags.NONE,
            self._on_prepare_for_sleep,
        )

    def _schedule(self, *, pointers: bool = False, keyboard: bool = False, delay_ms: int = 350) -> None:
        self._pending_pointers = self._pending_pointers or pointers
        self._pending_keyboard = self._pending_keyboard or keyboard
        if self._timer_id is not None:
            GLib.source_remove(self._timer_id)
        self._timer_id = GLib.timeout_add(delay_ms, self._flush)

    def _flush(self) -> bool:
        self._timer_id = None
        pointers = self._pending_pointers
        keyboard = self._pending_keyboard
        self._pending_pointers = False
        self._pending_keyboard = False

        if pointers and keyboard:
            mode = "--all"
        elif pointers:
            mode = "--pointers"
        elif keyboard:
            mode = "--keyboard"
        else:
            return False

        subprocess.run([INPUT_SCRIPT, mode], check=False)
        return False

    def _on_device_added(self, _seat: Gdk.Seat, device: Gdk.Device) -> None:
        if device.get_device_type() != Gdk.DeviceType.SLAVE:
            return
        name = device.get_name() or ""
        if "XTEST" in name:
            return

        src = device.get_source()
        if src in POINTER_SOURCES:
            self._schedule(pointers=True)
        elif src == Gdk.InputSource.KEYBOARD:
            self._schedule(keyboard=True)

    def _on_prepare_for_sleep(
        self,
        _conn: Gio.DBusConnection,
        _sender: str,
        _obj_path: str,
        _iface: str,
        _signal_name: str,
        params: GLib.Variant,
    ) -> None:
        going_to_sleep = bool(params.unpack()[0])
        if not going_to_sleep:
            self._schedule(pointers=True, delay_ms=1000)


def main() -> None:
    _lock_fh = acquire_single_instance()
    watcher = InputWatcher()
    _ = watcher  # keep reference alive

    loop = GLib.MainLoop()
    for sig in (signal.SIGHUP, signal.SIGTERM, signal.SIGINT):
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, sig, lambda *_: (loop.quit(), False)[1])

    loop.run()


if __name__ == "__main__":
    main()
