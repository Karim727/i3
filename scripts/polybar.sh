#!/usr/bin/env bash
# Launch Polybar on primary and secondary monitors if polybar is installed.

set -u

if [ "${1:-}" = "--toggle" ]; then
    if pgrep -xu "$USER" polybar >/dev/null 2>&1 && command -v polybar-msg >/dev/null 2>&1; then
        polybar-msg cmd toggle >/dev/null 2>&1 || true
    elif command -v i3-msg >/dev/null 2>&1; then
        i3-msg bar mode toggle >/dev/null 2>&1 || true
    fi
    exit 0
fi

command -v polybar >/dev/null 2>&1 || exit 0

CFG="${HOME}/.config/i3/polybar.ini"
[ -r "$CFG" ] || exit 0

# Ensure any existing bars are cleanly stopped before relaunching
polybar-msg cmd quit >/dev/null 2>&1 || true
pkill -xu "$USER" polybar 2>/dev/null || true

for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -xu "$USER" polybar >/dev/null 2>&1 || break
    sleep 0.1
done

primary=$(xrandr --query 2>/dev/null | awk '/ connected primary/{print $1; exit}')
outputs=()
while IFS= read -r out; do
    [ -n "$out" ] && outputs+=("$out")
done < <(xrandr --query 2>/dev/null | awk '/ connected/{print $1}')

if [ "${#outputs[@]}" -eq 0 ]; then
    MONITOR="" polybar -q -c "$CFG" main >/dev/null 2>&1 &
    exit 0
fi

[ -z "$primary" ] && primary="${outputs[0]}"

for out in "${outputs[@]}"; do
    if [ "$out" = "$primary" ]; then
        MONITOR="$out" polybar -q -c "$CFG" main >/dev/null 2>&1 &
    else
        MONITOR="$out" polybar -q -c "$CFG" secondary >/dev/null 2>&1 &
    fi
done
