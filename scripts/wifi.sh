#!/usr/bin/env bash
# Wi-Fi signal block for i3blocks (intentionally omits the network SSID).

THEME_FILE="${HOME}/.config/i3/themes/current.sh"
[ -r "$THEME_FILE" ] && . "$THEME_FILE"

if [ "${BLOCK_BUTTON:-}" = "1" ]; then
    nohup nm-connection-editor >/dev/null 2>&1 &
fi

# Read signal quality from /proc/net/wireless (70 is standard max link quality)
line=$(awk 'NR > 2 { print $3; exit }' /proc/net/wireless 2>/dev/null)
if [ -n "$line" ]; then
    raw=${line%.*}
    pct=$(( raw * 100 / 70 ))
    [ "$pct" -gt 100 ] && pct=100
    if [ "${1:-}" = "--polybar" ]; then
        printf '%%{F%s}󰖩 %s%%%%{F-}\n' "${THEME_GREEN:-#a6e3a1}" "$pct"
    else
        echo "WiFi ${pct}%"
        echo "WiFi ${pct}%"
        echo "${THEME_GREEN:-#a6e3a1}"
    fi
else
    if [ "${1:-}" = "--polybar" ]; then
        printf '%%{F%s}󰖭 down%%{F-}\n' "${THEME_RED:-#f38ba8}"
    else
        echo "WiFi down"
        echo "WiFi down"
        echo "${THEME_RED:-#f38ba8}"
    fi
fi
