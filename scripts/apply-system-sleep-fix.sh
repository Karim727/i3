#!/usr/bin/env bash
# Root-level fixes for lid-close suspend across all scenarios (battery, AC, docked/HDMI,
# locked/idle, X11/i3 + NVIDIA + autorandr).
# Run with: sudo ~/.config/i3/scripts/apply-system-sleep-fix.sh

set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "Please run as root: sudo $0" >&2
    exit 1
fi

echo "[1/5] Configuring systemd-logind for all lid-close scenarios..."
mkdir -p /etc/systemd/logind.conf.d
cat <<'EOF' > /etc/systemd/logind.conf.d/99-lid-suspend.conf
[Login]
HandleLidSwitch=suspend
HandleLidSwitchExternalPower=suspend
HandleLidSwitchDocked=suspend
LidSwitchIgnoreInhibited=yes
SleepOperation=suspend
EOF

echo "[2/5] Disabling autorandr-lid-listener (prevents lid-close xrandr/NVIDIA suspend race)..."
systemctl disable --now autorandr-lid-listener.service 2>/dev/null || true
systemctl mask autorandr-lid-listener.service

echo "[3/5] Moving autorandr execution strictly to post-resume..."
systemctl disable autorandr.service 2>/dev/null || true
mkdir -p /etc/systemd/system/autorandr.service.d
cat <<'EOF' > /etc/systemd/system/autorandr.service.d/no-suspend-race.conf
[Unit]
After=systemd-suspend.service systemd-hibernate.service systemd-hybrid-sleep.service systemd-suspend-then-hibernate.service nvidia-resume.service

[Service]
ExecCondition=/bin/sh -c '! systemctl is-active --quiet sleep.target nvidia-suspend.service systemd-suspend.service'
EOF

cat <<'EOF' > /etc/systemd/system/autorandr-resume.service
[Unit]
Description=Run autorandr after system resume
After=systemd-suspend.service systemd-hibernate.service systemd-hybrid-sleep.service systemd-suspend-then-hibernate.service nvidia-resume.service
ConditionPathExists=/usr/bin/autorandr

[Service]
Type=oneshot
ExecStart=/usr/bin/autorandr --batch --change --default default

[Install]
WantedBy=systemd-suspend.service systemd-hibernate.service systemd-hybrid-sleep.service systemd-suspend-then-hibernate.service
EOF
systemctl daemon-reload
systemctl enable autorandr-resume.service

echo "[4/5] Restoring VT switching in /usr/bin/nvidia-sleep.sh..."
if [[ -f /usr/bin/nvidia-sleep.sh ]]; then
    sed -i -E 's|^#\s*(chvt "\$\{XORG_PID\}")$|        \1|; s|^#\s*(chvt 63)$|        \1|' /usr/bin/nvidia-sleep.sh
    grep -n "chvt" /usr/bin/nvidia-sleep.sh
fi

echo "[5/5] Disabling USB mouse/keyboard wakeup to prevent spurious wakeups while lid is closed..."
cat <<'EOF' > /etc/udev/rules.d/99-disable-usb-hid-wakeup.rules
# Prevent external USB mouse/keyboard from waking a suspended/closed laptop
ACTION=="add|change", SUBSYSTEM=="usb", DRIVER=="usb", ATTR{idVendor}=="258a", ATTR{idProduct}=="2023", ATTR{power/wakeup}="disabled"
ACTION=="add|change", SUBSYSTEM=="usb", DRIVER=="usb", ATTR{idVendor}=="258a", ATTR{idProduct}=="002a", ATTR{power/wakeup}="disabled"
EOF
for dev in /sys/bus/usb/devices/*; do
    if [[ -f "$dev/idVendor" && -f "$dev/idProduct" && -f "$dev/power/wakeup" ]]; then
        vid=$(cat "$dev/idVendor" 2>/dev/null || true)
        pid=$(cat "$dev/idProduct" 2>/dev/null || true)
        if [[ "$vid" == "258a" && ( "$pid" == "2023" || "$pid" == "002a" ) ]]; then
            echo disabled > "$dev/power/wakeup"
        fi
    fi
done
udevadm control --reload-rules

echo "[6/6] Removing disable-acpi-wakeup.service (prevents NVIDIA PCIe AER BadTLP freeze on resume)..."
systemctl disable --now disable-acpi-wakeup.service 2>/dev/null || true
rm -f /etc/systemd/system/disable-acpi-wakeup.service
systemctl daemon-reload

echo "Reloading systemd-logind..."
systemctl reload systemd-logind

echo "Done! Verify with: systemd-analyze cat-config systemd/logind.conf | grep -v '^#' | grep -v '^$'"
