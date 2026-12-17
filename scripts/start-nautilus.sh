#!/usr/bin/env bash
# Ensure xdg-desktop-portal-gtk is alive on the current X11 display before
# starting Nautilus so libadwaita reads the dark color-scheme instead of
# timing out and falling back to light mode.

set -u

dbus-update-activation-environment --systemd DISPLAY XAUTHORITY XDG_CURRENT_DESKTOP >/dev/null 2>&1 || true

systemctl --user restart xdg-desktop-portal-gtk.service >/dev/null 2>&1 || true

# Verify the portal responds with settings; if xdg-desktop-portal itself is
# stuck from a previous session, restart it as well.
if ! gdbus call --session --timeout 5 \
    --dest org.freedesktop.portal.Desktop \
    --object-path /org/freedesktop/portal/desktop \
    --method org.freedesktop.portal.Settings.Read \
    org.freedesktop.appearance color-scheme >/dev/null 2>&1; then
    systemctl --user restart xdg-desktop-portal.service >/dev/null 2>&1 || true
fi

exec nautilus "$@"
