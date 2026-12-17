#!/usr/bin/env bash
# Brightness block for i3blocks using brightnessctl.
# Supports scroll up/down and --up/--down with dunst OSD notifications.

get_pct() {
    local cur max
    cur=$(brightnessctl --class=backlight get 2>/dev/null) || return 1
    max=$(brightnessctl --class=backlight max 2>/dev/null) || return 1
    [ "$max" -gt 0 ] 2>/dev/null || return 1
    echo $(( (cur * 100 + max / 2) / max ))
}

send_osd() {
    command -v dunstify >/dev/null 2>&1 || return 0
    local pct="$1"
    dunstify -a "Brightness" -u low -r 9103 \
        -h string:x-dunst-stack-tag:brightness \
        -h int:value:"$pct" \
        -i display-brightness-symbolic "Brightness" "${pct}%" >/dev/null 2>&1 || true
}

case "${1:-}" in
    --up)
        brightnessctl -q --class=backlight set +5%
        pkill -RTMIN+2 i3blocks 2>/dev/null || true
        command -v polybar-msg >/dev/null 2>&1 && polybar-msg action "#brightness.hook.0" >/dev/null 2>&1 || true
        pct=$(get_pct) && send_osd "$pct"
        exit 0
        ;;
    --down)
        brightnessctl -q --class=backlight set 5%-
        pkill -RTMIN+2 i3blocks 2>/dev/null || true
        command -v polybar-msg >/dev/null 2>&1 && polybar-msg action "#brightness.hook.0" >/dev/null 2>&1 || true
        pct=$(get_pct) && send_osd "$pct"
        exit 0
        ;;
esac

case "${BLOCK_BUTTON:-}" in
    4) brightnessctl -q --class=backlight set +5% ;;
    5) brightnessctl -q --class=backlight set 5%- ;;
esac

if pct=$(get_pct); then
    if [ "${1:-}" = "--polybar" ]; then
        echo "󰃠 ${pct}%"
    else
        echo "Bri ${pct}%"
        echo "Bri ${pct}%"
    fi
else
    if [ "${1:-}" = "--polybar" ]; then
        echo "󰃠 N/A"
    else
        echo "Bri N/A"
    fi
fi
