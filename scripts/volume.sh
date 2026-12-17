#!/usr/bin/env bash
# Volume block for i3blocks using PipeWire/WirePlumber (wpctl).
# Left-click: open rofi menu to switch output device or change volume.
# Right-click: toggle mic mute. Scroll up/down: +/- 5% volume.

set -u

ROFI_CFG="${HOME}/.config/i3/rofi.rasi"
THEME_FILE="${HOME}/.config/i3/themes/current.sh"
[ -r "$THEME_FILE" ] && . "$THEME_FILE"
BLOCK_SIGNAL=1

refresh_block() {
    pkill "-RTMIN+${BLOCK_SIGNAL}" i3blocks 2>/dev/null || true
    command -v polybar-msg >/dev/null 2>&1 && polybar-msg action "#volume.hook.0" >/dev/null 2>&1 || true
}

send_volume_osd() {
    command -v dunstify >/dev/null 2>&1 || return 0
    local vol_line pct icon label
    vol_line=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null) || return 0
    pct=$(awk '{ printf "%d", ($2 * 100) + 0.5 }' <<< "$vol_line")
    if grep -q '\[MUTED\]' <<< "$vol_line"; then
        icon="audio-volume-muted-symbolic"
        label="Muted (${pct}%)"
    else
        label="${pct}%"
        if (( pct == 0 )); then
            icon="audio-volume-muted-symbolic"
        elif (( pct < 34 )); then
            icon="audio-volume-low-symbolic"
        elif (( pct < 67 )); then
            icon="audio-volume-medium-symbolic"
        else
            icon="audio-volume-high-symbolic"
        fi
    fi
    dunstify -a "Volume" -u low -r 9101 \
        -h string:x-dunst-stack-tag:volume \
        -h int:value:"$pct" \
        -i "$icon" "Volume" "$label" >/dev/null 2>&1 || true
}

list_audio_source_ids() {
    wpctl status 2>/dev/null | awk '
    /^Audio$/ { in_audio=1; next }
    /^[A-Za-z]/ { in_audio=0; in_sources=0 }
    in_audio && /[├└]─ Sources:/ { in_sources=1; next }
    in_sources && /[├└]─|^[[:space:]]*$/ { in_sources=0 }
    in_sources && /[0-9]+\./ {
        line = $0
        sub(/^[^0-9]*/, "", line)
        split(line, a, /\./)
        if (a[1] ~ /^[0-9]+$/) print a[1]
    }'
}

all_mics_muted() {
    local ids=() id vol_line
    while IFS= read -r id; do
        [[ -n "$id" ]] && ids+=("$id")
    done < <(list_audio_source_ids)

    if (( ${#ids[@]} == 0 )); then
        vol_line=$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null) || return 1
        grep -q '\[MUTED\]' <<< "$vol_line"
        return $?
    fi

    for id in "${ids[@]}"; do
        vol_line=$(wpctl get-volume "$id" 2>/dev/null) || continue
        if ! grep -q '\[MUTED\]' <<< "$vol_line"; then
            return 1
        fi
    done
    return 0
}

toggle_all_mics() {
    local ids=() id target=0
    while IFS= read -r id; do
        [[ -n "$id" ]] && ids+=("$id")
    done < <(list_audio_source_ids)

    if (( ${#ids[@]} == 0 )); then
        wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle
        return
    fi

    # Mute all if any input is unmuted; otherwise unmute all.
    if ! all_mics_muted; then
        target=1
    fi

    for id in "${ids[@]}"; do
        wpctl set-mute "$id" "$target"
    done
}

send_mic_osd() {
    command -v dunstify >/dev/null 2>&1 || return 0
    local icon label
    if all_mics_muted; then
        icon="audio-input-microphone-muted-symbolic"
        label="Muted"
    else
        icon="audio-input-microphone-high-symbolic"
        label="Unmuted"
    fi
    dunstify -a "Microphone" -u low -r 9102 \
        -h string:x-dunst-stack-tag:mic \
        -i "$icon" "Microphone" "$label" >/dev/null 2>&1 || true
}

list_sinks() {
    wpctl status 2>/dev/null | awk '
    /[├└]─ Sinks:/ { in_sinks=1; next }
    in_sinks && /[├└]─|^[[:space:]]*$/ { in_sinks=0 }
    in_sinks && /[0-9]+\./ {
        active = ($0 ~ /\*/) ? "*" : " "
        line = $0
        sub(/^[^0-9]*/, "", line)
        split(line, a, /\.[[:space:]]+/)
        id = a[1]
        rest = substr(line, length(id) + 2)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", rest)
        pct = ""
        if (match(rest, /\[vol: ([0-9.]+)( MUTED)?\]/, m)) {
            pct = sprintf(" (%d%%%s)", int(m[1] * 100 + 0.5), m[2] != "" ? " muted" : "")
            sub(/[[:space:]]*\[vol:[^\]]*\]/, "", rest)
        }
        gsub(/[[:space:]]+$/, "", rest)
        printf "[%s] %s%s [%s]\n", active, rest, pct, id
    }'
}

open_menu() {
    local menu_lines=()
    while IFS= read -r line; do
        [[ -n "$line" ]] && menu_lines+=("$line")
    done < <(list_sinks)

    menu_lines+=(
        "Volume +10%"
        "Volume -10%"
        "Set Volume 25%"
        "Set Volume 50%"
        "Set Volume 75%"
        "Set Volume 100%"
        "Toggle Mute"
    )

    local n_lines=${#menu_lines[@]}
    (( n_lines > 10 )) && n_lines=10

    local choice
    choice=$(printf '%s\n' "${menu_lines[@]}" | \
        rofi -config "$ROFI_CFG" -dmenu -i -p "Audio" \
             -theme-str "window { width: 520px; } listview { lines: ${n_lines}; }") || return 0

    case "$choice" in
        "Volume +10%")
            wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 10%+
            ;;
        "Volume -10%")
            wpctl set-volume @DEFAULT_AUDIO_SINK@ 10%-
            ;;
        "Set Volume "*)
            local pct="${choice#Set Volume }"
            wpctl set-volume @DEFAULT_AUDIO_SINK@ "$pct"
            ;;
        "Toggle Mute")
            wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
            ;;
        \[*\]\ *\[*\])
            if [[ "$choice" =~ \[([0-9]+)\]$ ]]; then
                local sink_id="${BASH_REMATCH[1]}"
                wpctl set-default "$sink_id"
                notify-send -a "Audio" "Output changed" "${choice% \[*\]}" >/dev/null 2>&1 || true
            fi
            ;;
    esac
    refresh_block
}

case "${1:-}" in
    --menu)
        open_menu >/dev/null 2>&1 &
        exit 0
        ;;
    --up)
        wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+
        refresh_block
        send_volume_osd
        exit 0
        ;;
    --down)
        wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-
        refresh_block
        send_volume_osd
        exit 0
        ;;
    --mute)
        wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle
        refresh_block
        send_volume_osd
        exit 0
        ;;
    --mic-mute)
        toggle_all_mics
        refresh_block
        send_mic_osd
        exit 0
        ;;
esac

case "${BLOCK_BUTTON:-}" in
    1) open_menu >/dev/null 2>&1 & ;;
    3) toggle_all_mics; send_mic_osd ;;
    4) wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+ ;;
    5) wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%- ;;
esac

read_status_once() {
    wpctl status 2>/dev/null | awk '
    /^Audio$/ { in_audio=1; next }
    /^[A-Za-z]/ { in_audio=0; in_sinks=0; in_sources=0 }
    in_audio && /[├└]─ Sinks:/ { in_sinks=1; in_sources=0; next }
    in_audio && /[├└]─ Sources:/ { in_sources=1; in_sinks=0; next }
    (in_sinks || in_sources) && /[├└]─|^[[:space:]]*$/ { in_sinks=0; in_sources=0 }
    in_sinks && /\*/ && match($0, /\[vol: ([0-9.]+)( MUTED)?\]/, m) {
        sink_pct = int(m[1] * 100 + 0.5)
        sink_muted = (m[2] != "") ? 1 : 0
    }
    in_sources && /[0-9]+\./ {
        src_count++
        if ($0 !~ /\[vol:[^\]]*MUTED\]/) src_unmuted=1
    }
    END {
        if (sink_pct == "") exit 1
        mics_muted = (src_count == 0) ? -1 : (src_unmuted ? 0 : 1)
        printf "%d %d %d\n", sink_pct, sink_muted, mics_muted
    }'
}

if parsed=$(read_status_once); then
    read -r pct is_sink_muted mics_muted <<< "$parsed"
    if [[ "$mics_muted" -eq -1 ]]; then
        if all_mics_muted; then
            mics_muted=1
        else
            mics_muted=0
        fi
    fi
else
    vol_line=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null) || {
        echo "Vol N/A"
        exit 0
    }
    pct=$(awk '{ printf "%d", ($2 * 100) + 0.5 }' <<< "$vol_line")
    if grep -q '\[MUTED\]' <<< "$vol_line"; then
        is_sink_muted=1
    else
        is_sink_muted=0
    fi
    if all_mics_muted; then
        mics_muted=1
    else
        mics_muted=0
    fi
fi

mic_suffix=""
if (( mics_muted == 1 )); then
    mic_suffix=" "$'\U000f036d'
fi

if (( is_sink_muted == 1 )); then
    if [[ "${1:-}" == "--polybar" ]]; then
        printf '%%{F%s}󰝟 %s%%%s%%{F-}\n' "${THEME_YELLOW:-#f9e2af}" "$pct" "$mic_suffix"
    else
        echo "Vol muted (${pct}%)${mic_suffix}"
        echo "Vol muted${mic_suffix}"
        echo "${THEME_YELLOW:-#f9e2af}"
    fi
else
    if [[ "${1:-}" == "--polybar" ]]; then
        if (( pct == 0 )); then
            vicon="󰕿"
        elif (( pct < 50 )); then
            vicon="󰖀"
        else
            vicon="󰕾"
        fi
        echo "${vicon} ${pct}%${mic_suffix}"
    else
        echo "Vol ${pct}%${mic_suffix}"
        echo "Vol ${pct}%${mic_suffix}"
    fi
fi
