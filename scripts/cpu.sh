#!/usr/bin/env bash
# Minimal CPU usage block for i3blocks using /proc/stat deltas.

STATE_FILE="/run/user/$(id -u)/i3blocks_cpu.stat"
THEME_FILE="${HOME}/.config/i3/themes/current.sh"
[ -r "$THEME_FILE" ] && . "$THEME_FILE"

read_cpu() {
    awk '/^cpu / {
        idle = $5 + $6
        total = $2 + $3 + $4 + $5 + $6 + $7 + $8 + $9
        print total, idle
        exit
    }' /proc/stat
}

read -r cur_total cur_idle < <(read_cpu)

if [ -r "$STATE_FILE" ]; then
    read -r prev_total prev_idle < "$STATE_FILE"
else
    prev_total=$cur_total
    prev_idle=$cur_idle
    sleep 0.2
    read -r cur_total cur_idle < <(read_cpu)
fi

printf '%s %s\n' "$cur_total" "$cur_idle" > "$STATE_FILE"

dt=$(( cur_total - prev_total ))
di=$(( cur_idle - prev_idle ))

if [ "$dt" -gt 0 ]; then
    usage=$(( (100 * (dt - di) + dt / 2) / dt ))
else
    usage=0
fi

printf 'CPU %d%%\nCPU %d%%\n' "$usage" "$usage"
if [ "$usage" -ge 85 ]; then
    echo "${THEME_RED:-#f38ba8}"
elif [ "$usage" -ge 60 ]; then
    echo "${THEME_YELLOW:-#f9e2af}"
fi
