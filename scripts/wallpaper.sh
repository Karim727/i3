#!/usr/bin/env bash
# Wallpaper & solid background manager using feh + set-bg.py.
# Scans /home/karim/Downloads/Rand_wallpaper and persists selection across reloads.
# Usage:
#   wallpaper.sh --menu            Open rofi wallpaper picker
#   wallpaper.sh --apply           Apply saved wallpaper or solid theme color
#   wallpaper.sh --random          Pick and apply a random wallpaper
#   wallpaper.sh --solid           Switch to solid active theme color
#   wallpaper.sh --mode <fill|max> Set feh scaling mode (fill=crop, max=fit)
#   wallpaper.sh <image-path>      Set and apply a specific wallpaper

set -euo pipefail

I3_DIR="${HOME}/.config/i3"
THEMES_DIR="${I3_DIR}/themes"
ROFI_CFG="${I3_DIR}/rofi.rasi"
THEME_FILE="${THEMES_DIR}/current.sh"
SET_BG="${I3_DIR}/scripts/set-bg.py"
WALLPAPER_DIR="/home/karim/Downloads/Rand_wallpaper"
STATE_FILE="${THEMES_DIR}/current-wallpaper"
MODE_FILE="${THEMES_DIR}/current-wallpaper-mode"

load_theme_bg() {
    local THEME_BG="#1e1e2e"
    if [ -r "$THEME_FILE" ]; then
        # shellcheck disable=SC1090
        . "$THEME_FILE"
    fi
    printf '%s\n' "${THEME_BG:-#1e1e2e}"
}

current_selection() {
    if [ -r "$STATE_FILE" ]; then
        local val
        val=$(<"$STATE_FILE")
        if [ -n "$val" ]; then
            printf '%s\n' "$val"
            return 0
        fi
    fi
    printf 'solid\n'
}

current_mode() {
    if [ -r "$MODE_FILE" ]; then
        local m
        m=$(<"$MODE_FILE")
        if [ "$m" = "fill" ] || [ "$m" = "max" ]; then
            printf '%s\n' "$m"
            return 0
        fi
    fi
    printf 'fill\n'
}

write_atomic() {
    local target="$1"
    local content="$2"
    local tmp
    mkdir -p "$(dirname "$target")"
    tmp=$(mktemp "${target}.XXXXXX")
    printf '%s\n' "$content" > "$tmp"
    mv -f "$tmp" "$target"
}

list_wallpapers() {
    [ -d "$WALLPAPER_DIR" ] || return 0
    find "$WALLPAPER_DIR" -maxdepth 1 -type f \
        \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' -o -iname '*.bmp' \) \
        -print0 | LC_ALL=C sort -z
}

apply_solid_bg() {
    local bg="$1"
    if [ -x "$SET_BG" ]; then
        "$SET_BG" "$bg" 2>/dev/null || true
    elif command -v xsetroot >/dev/null 2>&1; then
        xsetroot -solid "$bg" 2>/dev/null || true
    fi
}

apply_current() {
    [ -n "${DISPLAY:-}" ] || return 0
    local sel bg mode feh_flag
    sel=$(current_selection)
    bg=$(load_theme_bg)
    mode=$(current_mode)

    if [ "$sel" = "solid" ] || [ ! -r "$sel" ] || ! command -v feh >/dev/null 2>&1; then
        apply_solid_bg "$bg"
        return 0
    fi

    if [ "$mode" = "max" ]; then
        feh_flag="--bg-max"
    else
        feh_flag="--bg-fill"
    fi

    feh --no-fehbg "$feh_flag" --image-bg "$bg" "$sel" 2>/dev/null || apply_solid_bg "$bg"
}

set_solid() {
    write_atomic "$STATE_FILE" "solid"
    apply_current
    command -v notify-send >/dev/null 2>&1 && \
        notify-send -a "Wallpaper" "Background: Solid theme color" >/dev/null 2>&1 || true
}

set_wallpaper() {
    local path="$1"
    [ -r "$path" ] || {
        echo "wallpaper.sh: unreadable file '${path}'" >&2
        exit 1
    }
    write_atomic "$STATE_FILE" "$path"
    apply_current
    command -v notify-send >/dev/null 2>&1 && \
        notify-send -a "Wallpaper" "Wallpaper: $(basename "$path")" >/dev/null 2>&1 || true
}

set_random() {
    local cur files=() f candidates=()
    cur=$(current_selection)
    while IFS= read -r -d '' f; do
        files+=("$f")
        [ "$f" != "$cur" ] && candidates+=("$f")
    done < <(list_wallpapers)

    if [ "${#files[@]}" -eq 0 ]; then
        command -v notify-send >/dev/null 2>&1 && \
            notify-send -a "Wallpaper" -u normal "No images found in ${WALLPAPER_DIR}" >/dev/null 2>&1 || true
        return 0
    fi

    local pool=("${candidates[@]}")
    [ "${#pool[@]}" -eq 0 ] && pool=("${files[@]}")
    local pick="${pool[$((RANDOM % ${#pool[@]}))]}"
    set_wallpaper "$pick"
}

toggle_mode() {
    local cur next
    cur=$(current_mode)
    if [ "$cur" = "fill" ]; then
        next="max"
    else
        next="fill"
    fi
    write_atomic "$MODE_FILE" "$next"
    apply_current
    command -v notify-send >/dev/null 2>&1 && \
        notify-send -a "Wallpaper" "Scaling mode: ${next}" >/dev/null 2>&1 || true
}

open_menu() {
    local cur mode mode_label
    cur=$(current_selection)
    mode=$(current_mode)
    if [ "$mode" = "max" ]; then
        mode_label="Scaling: Fit (no crop)"
    else
        mode_label="Scaling: Fill (crop)"
    fi

    local labels=() actions=() icons=()
    if [ "$cur" = "solid" ]; then
        labels+=("Solid (Theme Color) (active)")
    else
        labels+=("Solid (Theme Color)")
    fi
    actions+=("SOLID")
    icons+=("preferences-desktop-theme")

    labels+=("Random Wallpaper")
    actions+=("RANDOM")
    icons+=("media-playlist-shuffle")

    local f name label
    while IFS= read -r -d '' f; do
        name=$(basename "$f")
        if [ "$f" = "$cur" ]; then
            label="${name} (active)"
        else
            label="$name"
        fi
        labels+=("$label")
        actions+=("$f")
        icons+=("$f")
    done < <(list_wallpapers)

    labels+=("$mode_label")
    actions+=("TOGGLE_MODE")
    icons+=("zoom-fit-best")

    local n_lines=${#labels[@]}
    (( n_lines > 10 )) && n_lines=10

    local choice
    choice=$(
        for i in "${!labels[@]}"; do
            printf '%s\0icon\x1f%s\n' "${labels[$i]}" "${icons[$i]}"
        done | rofi -config "$ROFI_CFG" -dmenu -i -p "Wallpaper" \
            -theme-str "window { width: 460px; } listview { lines: ${n_lines}; } element-icon { size: 32px; }"
    ) || exit 0

    [ -n "$choice" ] || exit 0

    local idx
    for idx in "${!labels[@]}"; do
        if [ "${labels[$idx]}" = "$choice" ]; then
            case "${actions[$idx]}" in
                SOLID)       set_solid ;;
                RANDOM)      set_random ;;
                TOGGLE_MODE) toggle_mode ;;
                *)           set_wallpaper "${actions[$idx]}" ;;
            esac
            return 0
        fi
    done
}

case "${1:-}" in
    --menu|-m)
        open_menu
        ;;
    --apply|-a)
        apply_current
        ;;
    --random|-r)
        set_random
        ;;
    --solid|-s)
        set_solid
        ;;
    --mode)
        case "${2:-}" in
            fill|max)
                write_atomic "$MODE_FILE" "$2"
                apply_current
                ;;
            *)
                echo "Usage: wallpaper.sh --mode <fill|max>" >&2
                exit 2
                ;;
        esac
        ;;
    --help|-h|"")
        cat <<'EOF'
Usage: wallpaper.sh [--menu | --apply | --random | --solid | --mode <fill|max> | <image-path>]
EOF
        [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]
        ;;
    *)
        set_wallpaper "$1"
        ;;
esac
