#!/usr/bin/env python3
"""Control MPRIS media players over D-Bus with dunst OSD notifications.

Usage: media.py [--play-pause | --play | --pause | --stop | --next | --prev | --status]
"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

from gi.repository import Gio, GLib

MPRIS_PREFIX = "org.mpris.MediaPlayer2."
MPRIS_PATH = "/org/mpris/MediaPlayer2"
MPRIS_ROOT_IFACE = "org.mpris.MediaPlayer2"
MPRIS_PLAYER_IFACE = "org.mpris.MediaPlayer2.Player"
DBUS_PROPS_IFACE = "org.freedesktop.DBus.Properties"
DBUS_TIMEOUT_MS = 1500

STATE_FILE = Path(f"/run/user/{os.getuid()}/i3-media-last-player")


def clean_identity(raw: str, bus_name: str) -> str:
    if raw:
        lower = raw.lower()
        if "firefox" in lower:
            return "Firefox"
        return raw.strip()
    short = bus_name.removeprefix(MPRIS_PREFIX).split(".")[0]
    return short.capitalize() if short else "Media"


def truncate(text: str, limit: int = 64) -> str:
    text = " ".join(text.split())
    if len(text) <= limit:
        return text
    return text[: limit - 1].rstrip() + "…"


def list_players(bus: Gio.DBusConnection) -> list[dict]:
    try:
        res = bus.call_sync(
            "org.freedesktop.DBus",
            "/org/freedesktop/DBus",
            "org.freedesktop.DBus",
            "ListNames",
            None,
            None,
            Gio.DBusCallFlags.NONE,
            DBUS_TIMEOUT_MS,
            None,
        )
    except GLib.Error:
        return []

    names = [n for n in res.unpack()[0] if n.startswith(MPRIS_PREFIX)]
    players = []
    for name in names:
        try:
            player_props = bus.call_sync(
                name,
                MPRIS_PATH,
                DBUS_PROPS_IFACE,
                "GetAll",
                GLib.Variant("(s)", (MPRIS_PLAYER_IFACE,)),
                None,
                Gio.DBusCallFlags.NONE,
                DBUS_TIMEOUT_MS,
                None,
            ).unpack()[0]
        except GLib.Error:
            continue

        identity_raw = ""
        try:
            root_props = bus.call_sync(
                name,
                MPRIS_PATH,
                DBUS_PROPS_IFACE,
                "GetAll",
                GLib.Variant("(s)", (MPRIS_ROOT_IFACE,)),
                None,
                Gio.DBusCallFlags.NONE,
                DBUS_TIMEOUT_MS,
                None,
            ).unpack()[0]
            identity_raw = str(root_props.get("Identity", ""))
        except GLib.Error:
            pass

        metadata = player_props.get("Metadata") or {}
        title = str(metadata.get("xesam:title") or "").strip()
        artists = metadata.get("xesam:artist") or []
        artist = ", ".join(str(a).strip() for a in artists if str(a).strip()) if isinstance(artists, (list, tuple)) else str(artists).strip()

        players.append(
            {
                "bus_name": name,
                "identity": clean_identity(identity_raw, name),
                "status": str(player_props.get("PlaybackStatus") or "Stopped"),
                "can_control": bool(player_props.get("CanControl", True)),
                "title": title,
                "artist": artist,
            }
        )
    return players


def read_last_player() -> str | None:
    try:
        val = STATE_FILE.read_text(encoding="utf-8").strip()
        return val or None
    except OSError:
        return None


def write_last_player(bus_name: str) -> None:
    try:
        STATE_FILE.write_text(bus_name + "\n", encoding="utf-8")
    except OSError:
        pass


def choose_player(players: list[dict], last_player: str | None) -> dict | None:
    if not players:
        return None

    controllable = [p for p in players if p["can_control"]] or players

    playing = [p for p in controllable if p["status"] == "Playing"]
    if playing:
        for p in playing:
            if p["bus_name"] == last_player:
                return p
        return playing[0]

    if last_player:
        for p in controllable:
            if p["bus_name"] == last_player:
                return p

    paused = [p for p in controllable if p["status"] == "Paused"]
    if paused:
        return paused[0]

    return controllable[0]


def send_osd(icon: str, summary: str, body: str) -> None:
    if not shutil.which("dunstify"):
        return
    subprocess.run(
        [
            "dunstify",
            "-a",
            "Media",
            "-u",
            "low",
            "-r",
            "9104",
            "-h",
            "string:x-dunst-stack-tag:media",
            "-i",
            icon,
            summary,
            body,
        ],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )


def format_body(player: dict) -> str:
    parts = []
    if player["title"]:
        parts.append(truncate(player["title"]))
    meta_line = " · ".join(p for p in (truncate(player["artist"], 40) if player["artist"] else "", player["identity"]) if p)
    if meta_line:
        parts.append(meta_line)
    return "\n".join(parts) if parts else player["identity"]


def invoke_method(bus: Gio.DBusConnection, bus_name: str, method: str) -> bool:
    try:
        bus.call_sync(
            bus_name,
            MPRIS_PATH,
            MPRIS_PLAYER_IFACE,
            method,
            None,
            None,
            Gio.DBusCallFlags.NONE,
            DBUS_TIMEOUT_MS,
            None,
        )
        return True
    except GLib.Error:
        return False


def main() -> int:
    action = sys.argv[1] if len(sys.argv) > 1 else "--play-pause"
    bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
    players = list_players(bus)
    last_player = read_last_player()
    target = choose_player(players, last_player)

    if action == "--status":
        if not target:
            print("No active MPRIS players")
            return 0
        print(f"Target: {target['identity']} ({target['bus_name']}) [{target['status']}] - {target['title']}")
        for p in players:
            marker = "*" if p["bus_name"] == target["bus_name"] else " "
            print(f" {marker} {p['identity']} [{p['status']}] {p['title']}")
        return 0

    if not target:
        send_osd("audio-x-generic-symbolic", "Media", "No active player")
        return 0

    bus_name = target["bus_name"]
    write_last_player(bus_name)

    if action == "--play-pause":
        invoke_method(bus, bus_name, "PlayPause")
        if target["status"] == "Playing":
            send_osd("media-playback-pause-symbolic", "Paused", format_body(target))
        else:
            send_osd("media-playback-start-symbolic", "Playing", format_body(target))
    elif action == "--play":
        invoke_method(bus, bus_name, "Play")
        send_osd("media-playback-start-symbolic", "Playing", format_body(target))
    elif action == "--pause":
        invoke_method(bus, bus_name, "Pause")
        send_osd("media-playback-pause-symbolic", "Paused", format_body(target))
    elif action == "--stop":
        if not invoke_method(bus, bus_name, "Stop"):
            invoke_method(bus, bus_name, "Pause")
        send_osd("media-playback-stop-symbolic", "Stopped", format_body(target))
    elif action == "--next":
        invoke_method(bus, bus_name, "Next")
        send_osd("media-skip-forward-symbolic", "Next Track", format_body(target))
    elif action == "--prev":
        invoke_method(bus, bus_name, "Previous")
        send_osd("media-skip-backward-symbolic", "Previous Track", format_body(target))
    else:
        print(f"Unknown action: {action}", file=sys.stderr)
        return 2

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
