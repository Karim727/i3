#!/usr/bin/env bash
# Bluetooth block for i3blocks + rofi management menu using bluetoothctl.
# Left-click (or --menu): open rofi menu. Right-click: toggle power.

set -u

ROFI_CFG="${HOME}/.config/i3/rofi.rasi"
THEME_FILE="${HOME}/.config/i3/themes/current.sh"
[ -r "$THEME_FILE" ] && . "$THEME_FILE"
BLOCK_SIGNAL=3

refresh_block() {
    pkill "-RTMIN+${BLOCK_SIGNAL}" i3blocks 2>/dev/null || true
    command -v polybar-msg >/dev/null 2>&1 && polybar-msg action "#bluetooth.hook.0" >/dev/null 2>&1 || true
}

notify_bt() {
    notify-send -a "Bluetooth" -u "${2:-normal}" "$1" "${3:-}" >/dev/null 2>&1 || true
}

is_soft_blocked() {
    local dir
    for dir in /sys/class/rfkill/rfkill*; do
        [ -r "$dir/type" ] && [ -r "$dir/soft" ] || continue
        if [[ "$(<"$dir/type")" == "bluetooth" && "$(<"$dir/soft")" == "1" ]]; then
            return 0
        fi
    done
    if [[ ! -d /sys/class/rfkill ]]; then
        rfkill list bluetooth 2>/dev/null | grep -qi "Soft blocked: yes"
        return $?
    fi
    return 1
}

get_controller_info() {
    timeout 3 bluetoothctl show 2>/dev/null || true
}

is_powered() {
    local info="$1"
    grep -q "Powered: yes" <<< "$info"
}

toggle_power() {
    local info
    info=$(get_controller_info)
    if [[ -z "$info" ]]; then
        notify_bt "No Bluetooth controller found" "critical"
        return 1
    fi

    if is_powered "$info"; then
        timeout 5 bluetoothctl power off >/dev/null 2>&1 || true
        notify_bt "Bluetooth turned off"
    else
        if is_soft_blocked; then
            rfkill unblock bluetooth 2>/dev/null || true
        fi
        timeout 5 bluetoothctl power on >/dev/null 2>&1 || true
        notify_bt "Bluetooth turned on"
    fi
    refresh_block
}

extract_mac() {
    local text="$1"
    if [[ "$text" =~ \(([0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5})\)$ ]]; then
        printf '%s\n' "${BASH_REMATCH[1]}"
    fi
}

scan_and_pair_menu() {
    notify_bt "Scanning for Bluetooth devices (5s)..."
    timeout 7 bluetoothctl --timeout 5 scan on >/dev/null 2>&1 || true

    local devices_raw lines=()
    devices_raw=$(timeout 3 bluetoothctl devices 2>/dev/null || true)
    while IFS= read -r line; do
        [[ "$line" == Device\ * ]] || continue
        local _ mac name
        read -r _ mac name <<< "$line"
        [[ -n "$mac" ]] || continue
        lines+=("${name:-$mac} ($mac)")
    done <<< "$devices_raw"

    if [[ ${#lines[@]} -eq 0 ]]; then
        notify_bt "No Bluetooth devices found"
        return 0
    fi

    local choice mac
    choice=$(printf '%s\n' "${lines[@]}" | \
        rofi -config "$ROFI_CFG" -dmenu -i -p "Pair Bluetooth" \
             -theme-str 'window { width: 420px; } listview { lines: 8; }') || return 0
    mac=$(extract_mac "$choice")
    [[ -n "$mac" ]] || return 0

    notify_bt "Pairing & connecting..." "normal" "$choice"
    printf 'agent on\ndefault-agent\npair %s\ntrust %s\nconnect %s\nquit\n' "$mac" "$mac" "$mac" | \
        timeout 15 bluetoothctl >/dev/null 2>&1 || true

    if timeout 3 bluetoothctl info "$mac" 2>/dev/null | grep -q "Connected: yes"; then
        notify_bt "Connected" "normal" "$choice"
    else
        notify_bt "Failed to connect" "critical" "$choice"
    fi
    refresh_block
}

open_menu() {
    local info
    info=$(get_controller_info)
    if [[ -z "$info" ]]; then
        notify_bt "No Bluetooth controller found" "critical"
        return 1
    fi

    local menu_lines=()
    if ! is_powered "$info"; then
        menu_lines+=("Turn Bluetooth On")
    else
        declare -A connected_map=()
        local conn_raw paired_raw
        conn_raw=$(timeout 3 bluetoothctl devices Connected 2>/dev/null || true)
        while IFS= read -r line; do
            [[ "$line" == Device\ * ]] || continue
            local _ mac name
            read -r _ mac name <<< "$line"
            [[ -n "$mac" ]] || continue
            connected_map["$mac"]=1
            menu_lines+=("[Connected] ${name:-$mac} ($mac)")
        done <<< "$conn_raw"

        paired_raw=$(timeout 3 bluetoothctl devices Paired 2>/dev/null || true)
        while IFS= read -r line; do
            [[ "$line" == Device\ * ]] || continue
            local _ mac name
            read -r _ mac name <<< "$line"
            [[ -n "$mac" ]] || continue
            if [[ -z "${connected_map[$mac]:-}" ]]; then
                menu_lines+=("[Paired] ${name:-$mac} ($mac)")
            fi
        done <<< "$paired_raw"

        menu_lines+=("Scan for New Devices (5s)")
        if [[ ${#connected_map[@]} -gt 0 ]]; then
            menu_lines+=("Disconnect All")
        fi
        menu_lines+=("Turn Bluetooth Off")
    fi

    local n_lines=${#menu_lines[@]}
    (( n_lines > 8 )) && n_lines=8
    (( n_lines < 1 )) && n_lines=1

    local choice
    choice=$(printf '%s\n' "${menu_lines[@]}" | \
        rofi -config "$ROFI_CFG" -dmenu -i -p "Bluetooth" \
             -theme-str "window { width: 420px; } listview { lines: ${n_lines}; }") || return 0

    case "$choice" in
        "Turn Bluetooth On")
            toggle_power
            open_menu
            ;;
        "Turn Bluetooth Off")
            toggle_power
            ;;
        "Scan for New Devices (5s)")
            scan_and_pair_menu
            ;;
        "Disconnect All")
            local mac
            for mac in "${!connected_map[@]}"; do
                timeout 5 bluetoothctl disconnect "$mac" >/dev/null 2>&1 || true
            done
            notify_bt "Disconnected all Bluetooth devices"
            refresh_block
            ;;
        \[Connected\]\ *)
            local mac
            mac=$(extract_mac "$choice")
            if [[ -n "$mac" ]]; then
                timeout 5 bluetoothctl disconnect "$mac" >/dev/null 2>&1 || true
                notify_bt "Disconnected" "normal" "${choice#\[Connected\] }"
                refresh_block
            fi
            ;;
        \[Paired\]\ *)
            local mac
            mac=$(extract_mac "$choice")
            if [[ -n "$mac" ]]; then
                notify_bt "Connecting..." "normal" "${choice#\[Paired\] }"
                if timeout 12 bluetoothctl connect "$mac" >/dev/null 2>&1; then
                    notify_bt "Connected" "normal" "${choice#\[Paired\] }"
                else
                    notify_bt "Connection failed" "critical" "${choice#\[Paired\] }"
                fi
                refresh_block
            fi
            ;;
    esac
}

print_status() {
    local polybar_mode="${1:-0}"
    local status_line state count first_name bat
    if command -v busctl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
        status_line=$(
            timeout 3 busctl call org.bluez / org.freedesktop.DBus.ObjectManager GetManagedObjects --json=short 2>/dev/null \
            | jq -r '
                .data[0] | to_entries as $objs |
                ([$objs[] | select(.value["org.bluez.Adapter1"]) | .value["org.bluez.Adapter1"]]) as $adapters |
                if ($adapters | length) == 0 then "NONE"
                elif ([$adapters[] | select(.Powered.data == true)] | length) == 0 then "OFF"
                else
                    [ $objs[]
                      | select(.value["org.bluez.Device1"].Connected.data == true)
                      | {
                          name: ((.value["org.bluez.Device1"].Alias.data // .value["org.bluez.Device1"].Name.data // .value["org.bluez.Device1"].Address.data) | gsub("[\t\r\n]+"; " ")),
                          bat: (.value["org.bluez.Battery1"].Percentage.data // "")
                        }
                    ] as $devs |
                    if ($devs | length) == 0 then "ON"
                    else "CONN\t\($devs | length)\t\($devs[0].name)\t\($devs[0].bat)"
                    end
                end
            ' 2>/dev/null
        ) || status_line=""
    else
        status_line=""
    fi

    if [[ -z "$status_line" ]]; then
        local info
        info=$(get_controller_info)
        if [[ -z "$info" ]]; then
            status_line="NONE"
        elif ! is_powered "$info"; then
            status_line="OFF"
        else
            status_line="ON"
        fi
    fi

    IFS=$'\t' read -r state count first_name bat <<< "$status_line"

    if [[ "$state" == "NONE" ]]; then
        if (( polybar_mode == 1 )); then
            printf '%%{F%s}󰂲 N/A%%{F-}\n' "${THEME_MUTED:-#6c7086}"
        else
            echo "BT N/A"
            echo "BT N/A"
            echo "${THEME_MUTED:-#6c7086}"
        fi
        return 0
    fi

    if [[ "$state" == "OFF" ]] || is_soft_blocked; then
        if (( polybar_mode == 1 )); then
            printf '%%{F%s}󰂲 off%%{F-}\n' "${THEME_MUTED:-#6c7086}"
        else
            echo "BT off"
            echo "BT off"
            echo "${THEME_MUTED:-#6c7086}"
        fi
        return 0
    fi

    if [[ "$state" == "CONN" ]]; then
        local label="${first_name}"
        if [[ -n "$bat" ]]; then
            label="${label} ${bat}%"
        fi
        if (( count > 1 )); then
            label="${label} (+$((count - 1)))"
        fi
        if (( polybar_mode == 1 )); then
            printf '%%{F%s}󰂱 %s%%{F-}\n' "${THEME_GREEN:-#a6e3a1}" "$label"
        else
            echo "BT ${label}"
            echo "BT ${label}"
            echo "${THEME_GREEN:-#a6e3a1}"
        fi
    else
        if (( polybar_mode == 1 )); then
            printf '%%{F%s}󰂯 on%%{F-}\n' "${THEME_FG:-#cdd6f4}"
        else
            echo "BT on"
            echo "BT on"
            echo "${THEME_FG:-#cdd6f4}"
        fi
    fi
}

case "${1:-}" in
    --menu)
        open_menu >/dev/null 2>&1 &
        exit 0
        ;;
    --toggle-power)
        toggle_power >/dev/null 2>&1
        exit 0
        ;;
    --polybar)
        print_status 1
        exit 0
        ;;
esac

case "${BLOCK_BUTTON:-}" in
    1) open_menu >/dev/null 2>&1 & ;;
    3) toggle_power >/dev/null 2>&1 ;;
esac

print_status 0
