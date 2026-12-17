#!/usr/bin/env python3
"""Set a solid X11 root background color and update _XROOTPMAP_ID / ESETROOT_PMAP_ID
so compositors like picom (glx backend) repaint the background immediately.
"""

import ctypes
import sys

XA_PIXMAP = 20
PROP_MODE_REPLACE = 0
RETAIN_PERMANENT = 1


class XColor(ctypes.Structure):
    _fields_ = [
        ("pixel", ctypes.c_ulong),
        ("red", ctypes.c_ushort),
        ("green", ctypes.c_ushort),
        ("blue", ctypes.c_ushort),
        ("flags", ctypes.c_char),
        ("pad", ctypes.c_char),
    ]


def load_x11():
    x11 = ctypes.cdll.LoadLibrary("libX11.so.6")
    x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p

    x11.XDefaultScreen.argtypes = [ctypes.c_void_p]
    x11.XDefaultScreen.restype = ctypes.c_int

    x11.XRootWindow.argtypes = [ctypes.c_void_p, ctypes.c_int]
    x11.XRootWindow.restype = ctypes.c_ulong

    x11.XDefaultDepth.argtypes = [ctypes.c_void_p, ctypes.c_int]
    x11.XDefaultDepth.restype = ctypes.c_int

    x11.XDisplayWidth.argtypes = [ctypes.c_void_p, ctypes.c_int]
    x11.XDisplayWidth.restype = ctypes.c_int

    x11.XDisplayHeight.argtypes = [ctypes.c_void_p, ctypes.c_int]
    x11.XDisplayHeight.restype = ctypes.c_int

    x11.XDefaultColormap.argtypes = [ctypes.c_void_p, ctypes.c_int]
    x11.XDefaultColormap.restype = ctypes.c_ulong

    x11.XParseColor.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_char_p, ctypes.POINTER(XColor)]
    x11.XParseColor.restype = ctypes.c_int

    x11.XAllocColor.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(XColor)]
    x11.XAllocColor.restype = ctypes.c_int

    x11.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
    x11.XInternAtom.restype = ctypes.c_ulong

    x11.XGetWindowProperty.argtypes = [
        ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong,
        ctypes.c_long, ctypes.c_long, ctypes.c_int, ctypes.c_ulong,
        ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_int),
        ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
        ctypes.POINTER(ctypes.c_void_p),
    ]
    x11.XGetWindowProperty.restype = ctypes.c_int

    x11.XFree.argtypes = [ctypes.c_void_p]
    x11.XFree.restype = ctypes.c_int

    x11.XKillClient.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    x11.XKillClient.restype = ctypes.c_int

    x11.XCreatePixmap.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_uint, ctypes.c_uint, ctypes.c_uint]
    x11.XCreatePixmap.restype = ctypes.c_ulong

    x11.XCreateGC.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_void_p]
    x11.XCreateGC.restype = ctypes.c_void_p

    x11.XSetForeground.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ulong]
    x11.XSetForeground.restype = ctypes.c_int

    x11.XFillRectangle.argtypes = [
        ctypes.c_void_p, ctypes.c_ulong, ctypes.c_void_p,
        ctypes.c_int, ctypes.c_int, ctypes.c_uint, ctypes.c_uint,
    ]
    x11.XFillRectangle.restype = ctypes.c_int

    x11.XFreeGC.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    x11.XFreeGC.restype = ctypes.c_int

    x11.XChangeProperty.argtypes = [
        ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong,
        ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_int,
    ]
    x11.XChangeProperty.restype = ctypes.c_int

    x11.XSetWindowBackgroundPixmap.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong]
    x11.XSetWindowBackgroundPixmap.restype = ctypes.c_int

    x11.XClearWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    x11.XClearWindow.restype = ctypes.c_int

    x11.XSetCloseDownMode.argtypes = [ctypes.c_void_p, ctypes.c_int]
    x11.XSetCloseDownMode.restype = ctypes.c_int

    x11.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
    x11.XSync.restype = ctypes.c_int

    x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
    x11.XCloseDisplay.restype = ctypes.c_int

    return x11


def get_pixmap_prop(x11, dpy, root, atom):
    actual_type = ctypes.c_ulong()
    actual_fmt = ctypes.c_int()
    nitems = ctypes.c_ulong()
    bytes_after = ctypes.c_ulong()
    prop = ctypes.c_void_p()
    rc = x11.XGetWindowProperty(
        dpy, root, atom, 0, 1, 0, XA_PIXMAP,
        ctypes.byref(actual_type), ctypes.byref(actual_fmt),
        ctypes.byref(nitems), ctypes.byref(bytes_after), ctypes.byref(prop),
    )
    if rc != 0 or not prop.value:
        return None
    try:
        if actual_type.value == XA_PIXMAP and actual_fmt.value == 32 and nitems.value >= 1:
            return ctypes.cast(prop.value, ctypes.POINTER(ctypes.c_ulong))[0]
        return None
    finally:
        x11.XFree(prop)


def set_solid_bg(color_spec: str) -> int:
    x11 = load_x11()
    dpy = x11.XOpenDisplay(None)
    if not dpy:
        print("set-bg.py: cannot open X display", file=sys.stderr)
        return 1

    try:
        screen = x11.XDefaultScreen(dpy)
        root = x11.XRootWindow(dpy, screen)
        depth = x11.XDefaultDepth(dpy, screen)
        cmap = x11.XDefaultColormap(dpy, screen)
        width = max(1, x11.XDisplayWidth(dpy, screen))
        height = max(1, x11.XDisplayHeight(dpy, screen))

        color = XColor()
        if not x11.XParseColor(dpy, cmap, color_spec.encode("utf-8"), ctypes.byref(color)):
            print(f"set-bg.py: invalid color '{color_spec}'", file=sys.stderr)
            return 1
        if not x11.XAllocColor(dpy, cmap, ctypes.byref(color)):
            print(f"set-bg.py: cannot allocate color '{color_spec}'", file=sys.stderr)
            return 1

        atom_xroot = x11.XInternAtom(dpy, b"_XROOTPMAP_ID", 0)
        atom_eset = x11.XInternAtom(dpy, b"ESETROOT_PMAP_ID", 0)

        old_xroot = get_pixmap_prop(x11, dpy, root, atom_xroot)
        old_eset = get_pixmap_prop(x11, dpy, root, atom_eset)
        if old_xroot and old_eset and old_xroot == old_eset:
            x11.XKillClient(dpy, old_eset)

        pixmap = x11.XCreatePixmap(dpy, root, width, height, depth)
        gc = x11.XCreateGC(dpy, pixmap, 0, None)
        x11.XSetForeground(dpy, gc, color.pixel)
        x11.XFillRectangle(dpy, pixmap, gc, 0, 0, width, height)
        x11.XFreeGC(dpy, gc)

        px_val = ctypes.c_ulong(pixmap)
        x11.XChangeProperty(
            dpy, root, atom_xroot, XA_PIXMAP, 32, PROP_MODE_REPLACE,
            ctypes.byref(px_val), 1,
        )
        x11.XChangeProperty(
            dpy, root, atom_eset, XA_PIXMAP, 32, PROP_MODE_REPLACE,
            ctypes.byref(px_val), 1,
        )
        x11.XSetWindowBackgroundPixmap(dpy, root, pixmap)
        x11.XClearWindow(dpy, root)
        x11.XSetCloseDownMode(dpy, RETAIN_PERMANENT)
        x11.XSync(dpy, 0)
    finally:
        x11.XCloseDisplay(dpy)

    return 0


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: set-bg.py <#RRGGBB>", file=sys.stderr)
        return 2
    return set_solid_bg(sys.argv[1])


if __name__ == "__main__":
    raise SystemExit(main())
