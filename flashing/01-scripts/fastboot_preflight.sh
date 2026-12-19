#!/bin/bash
# READ-ONLY bootloader preflight.
#
# FORBIDDEN and absent from this file: `fastboot flash`, `fastboot erase`,
# `fastboot flashing unlock`, `fastboot oem unlock`, `fastboot -w`, any dd.
# The only state-changing command is `adb reboot bootloader` / `fastboot reboot`,
# both of which are ordinary reboots. No partition is written.
#
# usage: bash fastboot_preflight.sh [OUTPUT_DIR]
set -u

ADB=${ADB:-/Volumes/rain-shen/oppo/platform-tools/adb}
FASTBOOT=${FASTBOOT:-/Volumes/rain-shen/oppo/platform-tools/fastboot}
OUT=${1:-/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/02-设备资料/真机只读采集/2026-11-16}
mkdir -p "$OUT"

"$ADB" devices -l > "$OUT/before-reboot.txt"
echo "rebooting to bootloader (an ordinary reboot, no partition write)..."
"$ADB" reboot bootloader

# Wait once for the device to enumerate; this is a hardware state transition,
# not a retry loop around a failing command.
sleep 5

"$FASTBOOT" devices > "$OUT/fastboot-devices.txt" 2>&1
echo "fastboot devices: $(cat "$OUT/fastboot-devices.txt")"

# getvar writes its answers to stderr, hence 2>&1
"$FASTBOOT" getvar all > "$OUT/fastboot-getvar-all.txt" 2>&1
"$FASTBOOT" getvar unlocked > "$OUT/fastboot-unlocked.txt" 2>&1
"$FASTBOOT" getvar verifiedbootstate > "$OUT/fastboot-verifiedbootstate.txt" 2>&1
"$FASTBOOT" flashing get_unlock_ability > "$OUT/fastboot-unlock-ability.txt" 2>&1

echo "--- unlocked ---";        cat "$OUT/fastboot-unlocked.txt"
echo "--- verifiedbootstate ---"; cat "$OUT/fastboot-verifiedbootstate.txt"
echo "--- get_unlock_ability ---"; cat "$OUT/fastboot-unlock-ability.txt"

echo "returning to Android (ordinary reboot)..."
"$FASTBOOT" reboot
echo "DONE. No partition was written."
