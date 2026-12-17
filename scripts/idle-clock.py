#!/usr/bin/env python3
"""Fullscreen dark clock screensaver notifier for xss-lock (no password)."""

import os
import signal
from datetime import datetime

import gi

gi.require_version("Gdk", "3.0")
gi.require_version("GLibUnix", "2.0")
gi.require_version("Gtk", "3.0")
from gi.repository import Gdk, GLib, GLibUnix, Gtk  # noqa: E402


def load_theme_colors() -> tuple[str, str, str]:
    colors = {
        "THEME_BG": "#1e1e2e",
        "THEME_FG": "#cdd6f4",
        "THEME_ACCENT": "#89b4fa",
    }
    theme_path = os.path.expanduser("~/.config/i3/themes/current.sh")
    try:
        with open(theme_path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k = k.strip()
                if k in colors:
                    colors[k] = v.strip().strip("\"'")
    except OSError:
        pass
    return colors["THEME_BG"], colors["THEME_FG"], colors["THEME_ACCENT"]


BG_COLOR, FG_COLOR, ACCENT_COLOR = load_theme_colors()

CSS = f"""
window {{
    background-color: {BG_COLOR};
}}
#clock-time {{
    color: {FG_COLOR};
    font-family: "AdwaitaMono Nerd Font", "Adwaita Sans", monospace;
    font-size: 72px;
    font-weight: 600;
}}
#clock-date {{
    color: {ACCENT_COLOR};
    font-family: "AdwaitaMono Nerd Font", "Adwaita Sans", sans-serif;
    font-size: 18px;
}}
""".encode("utf-8")


class IdleClockApp:
    """Draws a blank dark window with a centered clock across all monitors."""

    def __init__(self) -> None:
        provider = Gtk.CssProvider()
        provider.load_from_data(CSS)
        screen = Gdk.Screen.get_default()
        if screen is not None:
            Gtk.StyleContext.add_provider_for_screen(
                screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
            )

        self.labels: list[tuple[Gtk.Label, Gtk.Label]] = []
        display = Gdk.Display.get_default()
        blank_cursor = (
            Gdk.Cursor.new_for_display(display, Gdk.CursorType.BLANK_CURSOR)
            if display is not None
            else None
        )

        n_monitors = display.get_n_monitors() if display is not None else 1
        for i in range(n_monitors):
            win = Gtk.Window(type=Gtk.WindowType.POPUP)
            win.set_decorated(False)
            win.set_skip_taskbar_hint(True)
            win.set_skip_pager_hint(True)
            win.set_keep_above(True)

            if display is not None:
                geom = display.get_monitor(i).get_geometry()
                win.move(geom.x, geom.y)
                win.set_default_size(geom.width, geom.height)
                win.resize(geom.width, geom.height)

            box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
            box.set_valign(Gtk.Align.CENTER)
            box.set_halign(Gtk.Align.CENTER)

            time_lbl = Gtk.Label(name="clock-time")
            date_lbl = Gtk.Label(name="clock-date")
            box.pack_start(time_lbl, False, False, 0)
            box.pack_start(date_lbl, False, False, 0)
            win.add(box)

            win.add_events(
                Gdk.EventMask.BUTTON_PRESS_MASK
                | Gdk.EventMask.POINTER_MOTION_MASK
            )
            win.connect("button-press-event", lambda *_: Gtk.main_quit())
            win.connect("motion-notify-event", self._on_motion)

            self.labels.append((time_lbl, date_lbl))
            win.show_all()

            gdk_win = win.get_window()
            if gdk_win is not None and blank_cursor is not None:
                gdk_win.set_cursor(blank_cursor)

        self._motion_origin: tuple[float, float] | None = None
        self._update_clock()
        GLib.timeout_add_seconds(1, self._update_clock)

    def _on_motion(self, _widget: Gtk.Widget, event: Gdk.EventMotion) -> bool:
        if self._motion_origin is None:
            self._motion_origin = (event.x_root, event.y_root)
            return False
        dx = abs(event.x_root - self._motion_origin[0])
        dy = abs(event.y_root - self._motion_origin[1])
        if dx > 6 or dy > 6:
            Gtk.main_quit()
        return False

    def _update_clock(self) -> bool:
        now = datetime.now()
        time_str = now.strftime("%H:%M")
        date_str = now.strftime("%a, %b %d")
        for time_lbl, date_lbl in self.labels:
            time_lbl.set_text(time_str)
            date_lbl.set_text(date_str)
        return True


def main() -> None:
    app = IdleClockApp()
    _ = app  # keep reference alive for GTK main loop

    for sig in (signal.SIGHUP, signal.SIGTERM, signal.SIGINT):
        GLibUnix.signal_add(GLib.PRIORITY_DEFAULT, sig, Gtk.main_quit)

    Gtk.main()


if __name__ == "__main__":
    main()
