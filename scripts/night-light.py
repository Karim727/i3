#!/usr/bin/env python3
"""GNOME-style Night Light for X11 using linear RandR CRTC gamma LUTs.

Unlike `xrandr --gamma`, which only bends midtones and leaves pure white (#FFFFFF)
at full brightness, scaling the linear CRTC gamma ramp lowers the green and blue
white-point ceilings so the entire screen—including white backgrounds—turns warm.
"""

from __future__ import annotations

import argparse
import ctypes
import math
import sys

DEFAULT_TEMP_K = 2700


class XRRScreenResources(ctypes.Structure):
    _fields_ = [
        ("timestamp", ctypes.c_ulong),
        ("configTimestamp", ctypes.c_ulong),
        ("ncrtc", ctypes.c_int),
        ("crtcs", ctypes.POINTER(ctypes.c_ulong)),
        ("noutput", ctypes.c_int),
        ("outputs", ctypes.POINTER(ctypes.c_ulong)),
        ("nmode", ctypes.c_int),
        ("modes", ctypes.c_void_p),
    ]


class XRRCrtcGamma(ctypes.Structure):
    _fields_ = [
        ("size", ctypes.c_int),
        ("red", ctypes.POINTER(ctypes.c_ushort)),
        ("green", ctypes.POINTER(ctypes.c_ushort)),
        ("blue", ctypes.POINTER(ctypes.c_ushort)),
    ]


def load_x11():
    x11 = ctypes.cdll.LoadLibrary("libX11.so.6")
    xrandr = ctypes.cdll.LoadLibrary("libXrandr.so.2")

    x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p
    x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
    x11.XCloseDisplay.restype = ctypes.c_int
    x11.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
    x11.XDefaultRootWindow.restype = ctypes.c_ulong

    xrandr.XRRGetScreenResourcesCurrent.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    xrandr.XRRGetScreenResourcesCurrent.restype = ctypes.POINTER(XRRScreenResources)
    xrandr.XRRFreeScreenResources.argtypes = [ctypes.POINTER(XRRScreenResources)]
    xrandr.XRRFreeScreenResources.restype = None

    xrandr.XRRGetCrtcGammaSize.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    xrandr.XRRGetCrtcGammaSize.restype = ctypes.c_int
    xrandr.XRRGetCrtcGamma.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    xrandr.XRRGetCrtcGamma.restype = ctypes.POINTER(XRRCrtcGamma)
    xrandr.XRRAllocGamma.argtypes = [ctypes.c_int]
    xrandr.XRRAllocGamma.restype = ctypes.POINTER(XRRCrtcGamma)
    xrandr.XRRSetCrtcGamma.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(XRRCrtcGamma)]
    xrandr.XRRSetCrtcGamma.restype = None
    xrandr.XRRFreeGamma.argtypes = [ctypes.POINTER(XRRCrtcGamma)]
    xrandr.XRRFreeGamma.restype = None

    return x11, xrandr


def kelvin_to_rgb(temp_k: int) -> tuple[float, float, float]:
    """Convert color temperature in Kelvin to normalized (R, G, B) multipliers."""
    temp = max(1000, min(10000, temp_k)) / 100.0

    if temp <= 66.0:
        r = 255.0
        g = 99.4708025861 * math.log(temp) - 161.1195681661
        b = 0.0 if temp <= 19.0 else 138.5177312231 * math.log(temp - 10.0) - 305.0447927307
    else:
        r = 329.698727446 * ((temp - 60.0) ** -0.1332047592)
        g = 288.1221695283 * ((temp - 60.0) ** -0.0755148492)
        b = 255.0

    clamp = lambda v: max(0.0, min(255.0, v)) / 255.0
    return clamp(r), clamp(g), clamp(b)


def is_night_light_on(xrandr, dpy: int, res) -> bool:
    for i in range(res.contents.ncrtc):
        crtc = res.contents.crtcs[i]
        size = xrandr.XRRGetCrtcGammaSize(dpy, crtc)
        if size <= 1:
            continue
        gamma = xrandr.XRRGetCrtcGamma(dpy, crtc)
        if not gamma:
            continue
        try:
            # Identity LUT has blue[size - 1] == 65535; warm LUT lowers blue ceiling.
            if gamma.contents.blue[size - 1] < 64000:
                return True
        finally:
            xrandr.XRRFreeGamma(gamma)
    return False


def set_rgb_scale(xrandr, dpy: int, res, scale: tuple[float, float, float]) -> None:
    r_scale, g_scale, b_scale = scale
    for i in range(res.contents.ncrtc):
        crtc = res.contents.crtcs[i]
        size = xrandr.XRRGetCrtcGammaSize(dpy, crtc)
        if size <= 1:
            continue
        gamma = xrandr.XRRAllocGamma(size)
        if not gamma:
            continue
        try:
            denom = float(size - 1)
            for idx in range(size):
                base = 65535.0 * (idx / denom)
                gamma.contents.red[idx] = min(65535, max(0, round(base * r_scale)))
                gamma.contents.green[idx] = min(65535, max(0, round(base * g_scale)))
                gamma.contents.blue[idx] = min(65535, max(0, round(base * b_scale)))
            xrandr.XRRSetCrtcGamma(dpy, crtc, gamma)
        finally:
            xrandr.XRRFreeGamma(gamma)


def main() -> int:
    parser = argparse.ArgumentParser(description="Control GNOME-style X11 Night Light")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--on", action="store_true", help="Enable Night Light")
    group.add_argument("--off", action="store_true", help="Disable Night Light")
    group.add_argument("--toggle", action="store_true", help="Toggle Night Light")
    group.add_argument("--status", action="store_true", help="Exit 0 if on, 1 if off")
    parser.add_argument("--temp", type=int, default=DEFAULT_TEMP_K, help="Color temperature in Kelvin")
    args = parser.parse_args()

    x11, xrandr = load_x11()
    dpy = x11.XOpenDisplay(None)
    if not dpy:
        print("night-light.py: failed to open X display", file=sys.stderr)
        return 2

    try:
        root = x11.XDefaultRootWindow(dpy)
        res = xrandr.XRRGetScreenResourcesCurrent(dpy, root)
        if not res:
            print("night-light.py: failed to get screen resources", file=sys.stderr)
            return 2
        try:
            currently_on = is_night_light_on(xrandr, dpy, res)
            if args.status:
                return 0 if currently_on else 1

            enable = args.on or (args.toggle and not currently_on)
            if enable:
                set_rgb_scale(xrandr, dpy, res, kelvin_to_rgb(args.temp))
                print(f"on:{args.temp}")
            else:
                set_rgb_scale(xrandr, dpy, res, (1.0, 1.0, 1.0))
                print("off")
            return 0
        finally:
            xrandr.XRRFreeScreenResources(res)
    finally:
        x11.XCloseDisplay(dpy)


if __name__ == "__main__":
    raise SystemExit(main())
