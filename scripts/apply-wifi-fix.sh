#!/usr/bin/env bash
# Root-level fix for MediaTek MT7921 (mt7921e) Wi-Fi dropping/stalling after
# lockscreen, idle, or s2idle suspend.
# Run with: sudo ~/.config/i3/scripts/apply-wifi-fix.sh

set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
    echo "Please run as root: sudo $0" >&2
    exit 1
fi

echo "[1/4] Disabling PCIe ASPM for mt7921e..."
cat <<'EOF' > /etc/modprobe.d/mt7921e.conf
# Prevent MT7921 from entering broken PCIe ASPM L1/L1.2 states during idle/lock/suspend
options mt7921e disable_aspm=1
EOF

echo "[2/4] Disabling D3cold for MT7921 PCIe device (14c3:7961)..."
cat <<'EOF' > /etc/udev/rules.d/99-mt7921e-no-d3cold.rules
ACTION=="add|change", SUBSYSTEM=="pci", ATTR{vendor}=="0x14c3", ATTR{device}=="0x7961", ATTR{d3cold_allowed}="0"
EOF
udevadm control --reload-rules
for dev in /sys/bus/pci/devices/*; do
    if [[ -f "$dev/vendor" && -f "$dev/device" && -f "$dev/d3cold_allowed" ]]; then
        ven=$(cat "$dev/vendor" 2>/dev/null || true)
        devid=$(cat "$dev/device" 2>/dev/null || true)
        if [[ "$ven" == "0x14c3" && "$devid" == "0x7961" ]]; then
            echo 0 > "$dev/d3cold_allowed"
        fi
    fi
done

echo "[3/4] Disabling NetworkManager Wi-Fi power saving globally..."
cat <<'EOF' > /etc/NetworkManager/conf.d/99-wifi-powersave-off.conf
[connection]
wifi.powersave = 2
EOF

echo "[4/4] Reloading mt7921e module and NetworkManager..."
modprobe -r mt7921e
modprobe mt7921e disable_aspm=1
systemctl restart NetworkManager

echo "Done! Verify with:"
echo "  cat /sys/module/mt7921e/parameters/disable_aspm   # should be Y"
echo "  iw dev wlp4s0 get power_save                      # should be off"
