#!/usr/bin/env bash
# Quick rofi file/folder opener indexing $HOME, ~/.config, and /mnt/Disk-D.

set -u

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}"
CACHE_FILE="$CACHE_DIR/rofi-files.index"
LOCK_FILE="$CACHE_DIR/rofi-files.lock"
ROFI_CFG="$HOME/.config/i3/rofi.rasi"
MAX_AGE_SEC=300

if command -v fd >/dev/null 2>&1; then
    FD_BIN="$(command -v fd)"
elif [ -x "$HOME/.local/bin/fd" ]; then
    FD_BIN="$HOME/.local/bin/fd"
else
    notify-send -u critical "File Opener" "fd not found in PATH or ~/.local/bin/fd"
    exit 1
fi

build_index() {
    mkdir -p "$CACHE_DIR"
    exec 9>"$LOCK_FILE"
    flock -n 9 || return 0

    local tmp
    tmp=$(mktemp "$CACHE_DIR/rofi-files.XXXXXX") || return 1

    local roots=()
    [ -d "$HOME" ] && roots+=("$HOME")
    [ -d "/mnt/Disk-D" ] && roots+=("/mnt/Disk-D")

    {
        if [ ${#roots[@]} -gt 0 ]; then
            "$FD_BIN" --follow \
                --exclude node_modules \
                --exclude .venv \
                --exclude venv \
                --exclude __pycache__ \
                --exclude target \
                --exclude '$RECYCLE.BIN' \
                --exclude 'System Volume Information' \
                . "${roots[@]}" 2>/dev/null
        fi
        if [ -d "$HOME/.config" ]; then
            "$FD_BIN" --max-depth 4 \
                --exclude BraveSoftware \
                --exclude google-chrome \
                --exclude Code \
                --exclude slack \
                --exclude discord \
                --exclude vesktop \
                --exclude pulse \
                . "$HOME/.config" 2>/dev/null
        fi
    } | sed "s|^$HOME/|~/|" \
      | awk -F/ '{ print NF "\t" length($0) "\t" $0 }' \
      | LC_ALL=C sort -t$'\t' -k1,1n -k2,2n -k3,3 \
      | cut -f3- > "$tmp"

    mv -f "$tmp" "$CACHE_FILE"
}

if [ "${1:-}" = "--refresh" ]; then
    build_index
    exit 0
fi

if [ ! -s "$CACHE_FILE" ]; then
    build_index
else
    mtime=$(stat -c %Y "$CACHE_FILE" 2>/dev/null || echo 0)
    now=$(date +%s)
    if [ $((now - mtime)) -ge "$MAX_AGE_SEC" ]; then
        "$0" --refresh >/dev/null 2>&1 &
    fi
fi

selection=$(rofi -config "$ROFI_CFG" \
    -dmenu -i -p "Files" \
    -matching fuzzy \
    -sort -sorting-method fzf \
    -threads 0 \
    -theme-str 'window { width: 720px; } listview { lines: 12; } entry { placeholder: "Open file or folder..."; }' \
    < "$CACHE_FILE") || exit 0

[ -z "$selection" ] && exit 0

target="${selection/#\~\//$HOME/}"
setsid -f xdg-open "$target" >/dev/null 2>&1
