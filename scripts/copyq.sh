#!/usr/bin/env bash
# Launch CopyQ on X11 (xcb) with TMPDIR inside ~/tmp/copyq so temporary
# drag-and-drop image files (CopyQ.XXXXXX.png) are readable by Snap-confined
# apps (Brave, Discord) as well as host apps (Nautilus).

set -u

APPDIR="/home/karim/.local/opt/copyq"
COPYQ_BIN="${APPDIR}/usr/bin/copyq"
DND_TMPDIR="${HOME}/tmp/copyq"

mkdir -p "${DND_TMPDIR}"
chmod 700 "${HOME}/tmp" "${DND_TMPDIR}" 2>/dev/null || true

# Clean up stale temporary drag-and-drop images older than 1 day on server start.
if [[ "${1:-}" == "--start-server" || "${1:-}" == "" ]]; then
    find "${DND_TMPDIR}" -maxdepth 1 -name 'CopyQ.*.png' -type f -mtime +1 -delete 2>/dev/null || true
fi

export APPDIR
export TMPDIR="${DND_TMPDIR}"
export QT_QPA_PLATFORM=xcb

exec "${COPYQ_BIN}" "$@"
