#!/usr/bin/env python3
"""Render and cache a minimal theme-matched PNG background for i3lock."""

import hashlib
import os
import socket
import sys

import cairo
import gi

gi.require_version("Gdk", "3.0")
gi.require_version("Pango", "1.0")
gi.require_version("PangoCairo", "1.0")
from gi.repository import Gdk, Pango, PangoCairo  # noqa: E402


def hex_to_rgb(hex_color: str) -> tuple[float, float, float]:
    h = hex_color.strip().lstrip("#")
    if len(h) != 6:
        return (0.12, 0.12, 0.18)
    return tuple(int(h[i : i + 2], 16) / 255.0 for i in (0, 2, 4))


def load_theme() -> dict[str, str]:
    theme = {
        "THEME_ID": "catppuccin-mocha",
        "THEME_BG": "#1e1e2e",
        "THEME_BG_ALT": "#181825",
        "THEME_SURFACE": "#313244",
        "THEME_FG": "#cdd6f4",
        "THEME_MUTED": "#6c7086",
        "THEME_ACCENT": "#89b4fa",
    }
    path = os.path.expanduser("~/.config/i3/themes/current.sh")
    try:
        with open(path, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                k = k.strip()
                if k in theme:
                    theme[k] = v.strip().strip("\"'")
    except OSError:
        pass
    return theme


def draw_centered_text(
    cr: cairo.Context,
    text: str,
    font_desc: str,
    color_rgba: tuple[float, float, float, float],
    cx: float,
    cy: float,
) -> None:
    layout = PangoCairo.create_layout(cr)
    layout.set_font_description(Pango.FontDescription(font_desc))
    layout.set_text(text, -1)
    _, logical = layout.get_pixel_extents()
    cr.set_source_rgba(*color_rgba)
    cr.move_to(cx - logical.width / 2.0 - logical.x, cy - logical.height / 2.0 - logical.y)
    PangoCairo.show_layout(cr, layout)


def get_monitors() -> tuple[int, int, list[tuple[int, int, int, int]]]:
    display = Gdk.Display.get_default()
    if display is None:
        return 1920, 1080, [(0, 0, 1920, 1080)]

    monitors: list[tuple[int, int, int, int]] = []
    max_w = 0
    max_h = 0
    for i in range(display.get_n_monitors()):
        g = display.get_monitor(i).get_geometry()
        monitors.append((g.x, g.y, g.width, g.height))
        max_w = max(max_w, g.x + g.width)
        max_h = max(max_h, g.y + g.height)

    if not monitors:
        return 1920, 1080, [(0, 0, 1920, 1080)]
    return max_w, max_h, monitors


def render(out_path: str, theme: dict[str, str], width: int, height: int, monitors: list[tuple[int, int, int, int]]) -> None:
    bg = hex_to_rgb(theme["THEME_BG"])
    bg_alt = hex_to_rgb(theme["THEME_BG_ALT"])
    surface_col = hex_to_rgb(theme["THEME_SURFACE"])
    fg = hex_to_rgb(theme["THEME_FG"])
    muted = hex_to_rgb(theme["THEME_MUTED"])
    accent = hex_to_rgb(theme["THEME_ACCENT"])

    surf = cairo.ImageSurface(cairo.FORMAT_ARGB32, width, height)
    cr = cairo.Context(surf)

    cr.set_source_rgb(*bg)
    cr.paint()

    user_host = f"{os.environ.get('USER', 'user')}@{socket.gethostname()}"

    for mx, my, mw, mh in monitors:
        cx = mx + mw / 2.0
        cy = my + mh / 2.0

        # Subtle radial accent glow behind the lock ring
        glow = cairo.RadialGradient(cx, cy, 20.0, cx, cy, 260.0)
        glow.add_color_stop_rgba(0.0, *accent, 0.09)
        glow.add_color_stop_rgba(1.0, *accent, 0.0)
        cr.set_source(glow)
        cr.arc(cx, cy, 260.0, 0.0, 2.0 * 3.141592653589793)
        cr.fill()

        # Minimal center medallion aligned with i3lock's unlock indicator
        cr.set_source_rgb(*bg_alt)
        cr.arc(cx, cy, 66.0, 0.0, 2.0 * 3.141592653589793)
        cr.fill()

        cr.set_source_rgb(*surface_col)
        cr.set_line_width(2.0)
        cr.arc(cx, cy, 66.0, 0.0, 2.0 * 3.141592653589793)
        cr.stroke()

        draw_centered_text(cr, "\U000f033e", "AdwaitaMono Nerd Font 28", (*accent, 1.0), cx, cy)
        draw_centered_text(cr, "LOCKED", "AdwaitaMono Nerd Font Bold 12", (*fg, 0.9), cx, cy - 118.0)
        draw_centered_text(cr, user_host, "AdwaitaMono Nerd Font 9", (*muted, 0.9), cx, cy - 96.0)
        draw_centered_text(
            cr,
            "Type password to unlock  •  Alt+Shift layout",
            "AdwaitaMono Nerd Font 9",
            (*muted, 0.8),
            cx,
            my + mh - 40.0,
        )

    tmp_path = f"{out_path}.tmp.{os.getpid()}"
    surf.write_to_png(tmp_path)
    os.replace(tmp_path, out_path)


def main() -> int:
    theme = load_theme()
    width, height, monitors = get_monitors()
    sig_src = f"v1:{theme['THEME_ID']}:{theme['THEME_BG']}:{theme['THEME_ACCENT']}:{width}x{height}:{monitors}"
    digest = hashlib.sha256(sig_src.encode("utf-8")).hexdigest()[:12]

    cache_dir = f"/run/user/{os.getuid()}"
    if not os.path.isdir(cache_dir):
        cache_dir = "/tmp"
    out_path = os.path.join(cache_dir, f"i3lock-bg-{digest}.png")

    if not os.path.exists(out_path):
        render(out_path, theme, width, height, monitors)

    print(out_path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
