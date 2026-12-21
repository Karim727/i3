#!/usr/bin/env bash
# Power menu for rofi + clickable power icon block for i3blocks.

ROFI_CFG="${HOME}/.config/i3/rofi.rasi"
THEME_FILE="${HOME}/.config/i3/themes/current.sh"
[ -r "$THEME_FILE" ] && . "$THEME_FILE"
NIGHT_LIGHT_SCRIPT="${HOME}/.config/i3/scripts/night-light.py"
NIGHT_TEMP_K=3800  # GNOME-like warm yellow tint

is_night_light_on() {
    "$NIGHT_LIGHT_SCRIPT" --status >/dev/null 2>&1
}

toggle_night_light() {
    if is_night_light_on; then
        "$NIGHT_LIGHT_SCRIPT" --off >/dev/null 2>&1 || true
        notify-send -a "Night Light" "Night Light Off" >/dev/null 2>&1 || true
    else
        "$NIGHT_LIGHT_SCRIPT" --on --temp "$NIGHT_TEMP_K" >/dev/null 2>&1 || true
        notify-send -a "Night Light" "Night Light On (${NIGHT_TEMP_K}K)" >/dev/null 2>&1 || true
    fi
}

open_menu() {
    local nl_label
    if is_night_light_on; then
        nl_label="Night Light: On"
    else
        nl_label="Night Light: Off"
    fi

    choice=$(printf "%s\nTheme\nWallpaper\nLock\nSuspend\nReboot\nShutdown\nLogout" "$nl_label" | \
        rofi -config "$ROFI_CFG" -dmenu -i -p "Power" \
             -theme-str 'window { width: 260px; } listview { lines: 8; }')

    case "$choice" in
        "Night Light: "*)
            toggle_night_light
            ;;
        Theme)
            exec "${HOME}/.config/i3/scripts/theme.sh" --menu
            ;;
        Wallpaper)
            exec "${HOME}/.config/i3/scripts/wallpaper.sh" --menu
            ;;
        Lock)
            if pgrep -xu "$USER" xss-lock >/dev/null 2>&1; then
                loginctl lock-session
            else
                "${HOME}/.config/i3/scripts/lock.sh"
            fi
            ;;
        Suspend)  systemctl suspend ;;
        Reboot)   systemctl reboot ;;
        Shutdown) systemctl poweroff ;;
        Logout)   i3-msg exit ;;
    esac
}

if [ "${1:-}" = "--menu" ] || [ "${BLOCK_BUTTON:-}" = "1" ]; then
    open_menu >/dev/null 2>&1 &
fi

# Output icon when invoked by i3blocks
if [ "${1:-}" != "--menu" ]; then
    echo "⏻"
    echo "⏻"
    echo "${THEME_RED:-#f38ba8}"
fi
