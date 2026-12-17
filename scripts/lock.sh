#!/usr/bin/env bash
# Wrapper for xss-lock --transfer-sleep-lock with i3lock.
# Dismisses idle-clock if open and closes $XSS_SLEEP_LOCK_FD as soon as i3lock
# has grabbed the screen so systemd-logind suspends without delay.

set -u

THEME_FILE="${HOME}/.config/i3/themes/current.sh"
[ -r "$THEME_FILE" ] && . "$THEME_FILE"
_BG="${THEME_BG:-#1e1e2e}"
LOCK_OPTS=(-c "${_BG#\#}" -k -e -f)
LOCK_BG_SCRIPT="${HOME}/.config/i3/scripts/lock-bg.py"
if [[ -x "$LOCK_BG_SCRIPT" ]]; then
    LOCK_IMG=$("$LOCK_BG_SCRIPT" 2>/dev/null || true)
    if [[ -n "$LOCK_IMG" && -s "$LOCK_IMG" ]]; then
        LOCK_OPTS+=(-i "$LOCK_IMG")
    fi
fi
UID_NUM="${UID:-$(id -u)}"

is_locked() {
    pgrep -xu "$UID_NUM" i3lock >/dev/null 2>&1
}

close_sleep_fd() {
    if [[ -n "${XSS_SLEEP_LOCK_FD:-}" && -e "/dev/fd/${XSS_SLEEP_LOCK_FD}" ]]; then
        exec {XSS_SLEEP_LOCK_FD}<&-
    fi
}

# Ensure idle-clock never races with i3lock for X11 pointer/keyboard grab.
pkill -xu "$UID_NUM" -f "idle-clock\.py" 2>/dev/null || true

if is_locked; then
    close_sleep_fd
    while is_locked; do
        sleep 0.5
    done
    exit 0
fi

if [[ -n "${XSS_SLEEP_LOCK_FD:-}" && -e "/dev/fd/${XSS_SLEEP_LOCK_FD}" ]]; then
    trap 'pkill -xu "$UID_NUM" i3lock 2>/dev/null || true' TERM INT

    locked=0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if i3lock "${LOCK_OPTS[@]}" {XSS_SLEEP_LOCK_FD}<&-; then
            locked=1
            break
        fi
        sleep 0.2
    done
    if [[ "$locked" -eq 1 ]]; then
        close_sleep_fd
        while is_locked; do
            sleep 0.5
        done
    else
        exit 1
    fi
else
    exec i3lock --nofork "${LOCK_OPTS[@]}"
fi
