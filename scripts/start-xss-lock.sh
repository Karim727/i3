#!/usr/bin/env bash
# Ensures xss-lock is running for manual lock (`loginctl lock-session`) and lid/sleep lock.
# Idle clock, lock, DPMS off, and suspend are handled by idle-suspend.py.

set -u

if pgrep -xu "$USER" xss-lock >/dev/null 2>&1; then
    exit 0
fi

session_args=()
if [[ -n "${XDG_SESSION_ID:-}" ]]; then
    session_args=(--session="$XDG_SESSION_ID")
fi

exec xss-lock "${session_args[@]}" \
    --transfer-sleep-lock \
    -- "${HOME}/.config/i3/scripts/lock.sh"
