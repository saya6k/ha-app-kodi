#!/bin/sh
# Read-only Phase 0 probe for ha-app-kodi.
# Run inside the Home Assistant SSH app (ha CLI + host sysfs visible).
# Does not modify Home Assistant, Supervisor, or the host.
set -u

section() {
    printf '\n== %s ==\n' "$1"
}

section "HA OS"
ha os info 2>/dev/null | grep -E '^(board|boot|version|data_disk):' || true
printf 'kernel: '; uname -a

section "DRM / GPU"
for card in /sys/class/drm/card*/device/uevent; do
    [ -f "$card" ] || continue
    printf '%s: ' "$(echo "$card" | cut -d/ -f5)"
    grep -E '^(DRIVER|OF_COMPATIBLE_0)=' "$card" 2>/dev/null | tr '\n' ' '
    printf '\n'
done
for conn in /sys/class/drm/card*-*; do
    [ -e "$conn" ] && basename "$conn"
done || true

section "Video decoders"
for name in /sys/class/video4linux/video*/name; do
    [ -f "$name" ] || continue
    printf '%s: %s\n' "$(basename "$(dirname "$name")")" "$(cat "$name" 2>/dev/null)"
done | sort -V || true

section "CEC"
ls -l /sys/class/cec/ 2>/dev/null || true

section "ALSA"
cat /proc/asound/cards 2>/dev/null || echo "(/proc/asound not visible in this container)"
ls /sys/class/sound/ 2>/dev/null || true

section "Input"
for ev in /sys/class/input/event*; do
    [ -e "$ev" ] && basename "$ev"
done || true

section "HA audio"
ha audio info 2>/dev/null || true

section "Relevant HA hardware devices (from Supervisor)"
ha hardware info --raw-json 2>/dev/null | python3 -c '
import json, sys
try:
    raw = json.load(sys.stdin)
except Exception:
    sys.exit(0)
data = raw.get("data", raw)
for item in data.get("devices", []) if isinstance(data, dict) else []:
    sub = str(item.get("subsystem") or "")
    path = str(item.get("dev_path") or "")
    if sub in ("drm", "cec", "sound", "input") or any(
        path.startswith(p) for p in ("/dev/dri", "/dev/cec", "/dev/snd", "/dev/input", "/dev/video")
    ):
        print(sub, path, item.get("name", ""))
' || true
