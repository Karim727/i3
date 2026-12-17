#!/usr/bin/env python3
"""Minimal prayer time block for i3blocks (Cairo winter times).

Matches the next/previous delta logic of salah_outfile/cpp2_calculation.cpp
using Python stdlib and a daily cache under XDG_CACHE_HOME.
"""

from datetime import datetime, timedelta
import json
import os
import re
import subprocess
import sys
import urllib.request

URL = "https://timesprayer.com/en/prayer-times-in-cairo.html"
CACHE_DIR = os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache"))
CACHE_FILE = os.path.join(CACHE_DIR, "i3_salah_cairo.json")
PRAYER_NAMES = ("Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha")


def fetch_times(today_str: str) -> dict[str, str] | None:
    try:
        req = urllib.request.Request(URL, headers={"User-Agent": "Mozilla/5.0"})
        with urllib.request.urlopen(req, timeout=5) as resp:
            html = resp.read().decode("utf-8", "ignore")
    except Exception:
        return None

    m = re.search(r"<tbody>(.*?)</tbody>", html, re.S)
    if not m:
        return None

    rows = re.findall(
        r"<tr[^>]*>\s*<td>\s*<strong>\s*(.*?)\s*</strong>\s*</td>\s*<td>\s*(.*?)\s*</td>",
        m.group(1),
        re.S,
    )
    times: dict[str, str] = {}
    for name, raw_time in rows:
        clean_name = re.sub(r"\s+", " ", name).strip()
        clean_time = re.sub(r"\s+", " ", raw_time).strip()
        if clean_name in PRAYER_NAMES:
            times[clean_name] = clean_time

    if len(times) < 5:
        return None

    os.makedirs(CACHE_DIR, exist_ok=True)
    with open(CACHE_FILE, "w", encoding="utf-8") as f:
        json.dump({"date": today_str, "times": times}, f)
    return times


def load_times(today_str: str) -> dict[str, str] | None:
    if os.path.exists(CACHE_FILE):
        try:
            with open(CACHE_FILE, "r", encoding="utf-8") as f:
                data = json.load(f)
            if data.get("date") == today_str and data.get("times"):
                return data["times"]
        except Exception:
            pass

    fetched = fetch_times(today_str)
    if fetched:
        return fetched

    # Fall back to last cached schedule if offline
    if os.path.exists(CACHE_FILE):
        try:
            with open(CACHE_FILE, "r", encoding="utf-8") as f:
                return json.load(f).get("times")
        except Exception:
            pass
    return None


def fmt_delta(seconds: int, sign: str) -> str:
    mins = max(0, abs(seconds) // 60)
    return f"{sign}{mins // 60}h {mins % 60}m"


def main() -> None:
    polybar_mode = "--polybar" in sys.argv
    notify_mode = "--notify" in sys.argv

    now = datetime.now()
    today = now.date()
    times = load_times(today.isoformat())
    if not times:
        if not notify_mode:
            print("󰥔 Salah N/A" if polybar_mode else "Salah N/A")
        return

    if notify_mode or os.environ.get("BLOCK_BUTTON") == "1":
        lines = [f"{name}: {times[name]}" for name in PRAYER_NAMES if name in times]
        subprocess.Popen(
            ["notify-send", "Cairo Prayer Times", "\n".join(lines)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if notify_mode:
            return

    schedule = []
    for name in PRAYER_NAMES:
        if name in times:
            t = datetime.strptime(times[name], "%I:%M %p").time()
            schedule.append((name, datetime.combine(today, t)))

    next_p = None
    prev_p = None
    for idx, (name, dt) in enumerate(schedule):
        if now < dt:
            next_p = (name, dt)
            prev_p = schedule[idx - 1] if idx > 0 else (schedule[-1][0], schedule[-1][1] - timedelta(days=1))
            break

    if next_p is None:
        next_p = (schedule[0][0], schedule[0][1] + timedelta(days=1))
        prev_p = schedule[-1]

    to_next = int((next_p[1] - now).total_seconds())
    from_prev = int((now - prev_p[1]).total_seconds())

    out = f"{next_p[0]} {fmt_delta(to_next, '-')} | {prev_p[0]} {fmt_delta(from_prev, '+')}"
    if polybar_mode:
        print(f"󰥔 {out}")
    else:
        print(out)
        print(out)


if __name__ == "__main__":
    main()
