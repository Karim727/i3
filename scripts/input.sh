#!/usr/bin/env bash
# Configure keyboard layout and XInput touchpad/mouse properties.
# Usage: input.sh [--all | --pointers | --keyboard]

set -u

apply_keyboard() {
  # Configure English (US) + Arabic layouts with Alt+Shift toggle
  setxkbmap -layout us,ara -option "" -option grp:alt_shift_toggle 2>/dev/null || true
}

apply_pointers() {
  # Configure touchpad tap-to-click and disable mouse acceleration (flat profile).
  local id props name
  while IFS= read -r id; do
    props=$(xinput list-props "$id" 2>/dev/null) || continue
    name=$(xinput list --name-only "$id" 2>/dev/null || true)

    # Enable tap-to-click and natural (reverse) scrolling on touchpads
    if echo "$name" | grep -qi "touchpad"; then
      if echo "$props" | grep -q "libinput Tapping Enabled ("; then
        xinput set-prop "$id" "libinput Tapping Enabled" 1 2>/dev/null || true
      fi
      if echo "$props" | grep -q "libinput Natural Scrolling Enabled ("; then
        xinput set-prop "$id" "libinput Natural Scrolling Enabled" 1 2>/dev/null || true
      fi
      continue
    fi

    # Disable pointer acceleration (flat profile: 0, 1, 0) on mice/pointers
    if echo "$props" | grep -q "libinput Accel Profile Enabled ("; then
      xinput set-prop "$id" "libinput Accel Profile Enabled" 0 1 0 2>/dev/null || true
    fi
  done < <(xinput list --id-only 2>/dev/null)
}

case "${1:---all}" in
  --pointers)
    apply_pointers
    ;;
  --keyboard)
    apply_keyboard
    ;;
  --all|*)
    apply_keyboard
    apply_pointers
    ;;
esac
