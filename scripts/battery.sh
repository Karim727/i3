#!/usr/bin/env bash
# Minimal battery block for i3blocks.

THEME_FILE="${HOME}/.config/i3/themes/current.sh"
[ -r "$THEME_FILE" ] && . "$THEME_FILE"

for bat in /sys/class/power_supply/BAT*; do
    [ -d "$bat" ] || continue
    cap=$(cat "$bat/capacity" 2>/dev/null || echo 0)
    status=$(cat "$bat/status" 2>/dev/null || echo "Unknown")

    case "$status" in
        Charging)    label="CHR" ;;
        Discharging) label="BAT" ;;
        Full)        label="FULL" ;;
        "Not charging") label="BAT" ;;
        *)           label="BAT" ;;
    esac

    echo "${label} ${cap}%"
    echo "${label} ${cap}%"
    if [ "$status" = "Discharging" ] && [ "$cap" -le 15 ]; then
        echo "${THEME_RED:-#f38ba8}"
    elif [ "$status" = "Charging" ]; then
        echo "${THEME_GREEN:-#a6e3a1}"
    fi
    exit 0
done

echo "AC"
