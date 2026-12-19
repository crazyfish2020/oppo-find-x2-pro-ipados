#!/bin/bash
# Run on the Mac while the phone is in TWRP.
#   ./run-split.sh          read-only check (default, writes nothing)
#   ./run-split.sh apply    write the new GPT after a typed confirmation
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ADB="${ADB:-/Volumes/rain-shen/oppo/platform-tools/adb}"
R=/tmp/unixnu-gpt-split
MODE="${1:-check}"
CONFIRM="23e4fe6c unixnu 34359738368"

cd "$HERE"
shasum -a 256 -c SHA256SUMS >/dev/null || { echo "STOP: local bundle corrupted"; exit 1; }
state="$("$ADB" get-state 2>/dev/null || true)"
[ "$state" = recovery ] || { echo "STOP: phone must be in TWRP (adb state: ${state:-none})"; exit 1; }
"$ADB" shell "rm -rf $R && mkdir -m 700 $R"
for f in split.sh SHA256SUMS gpt-primary.before gpt-backup.before gpt-primary.after gpt-backup.after; do
  "$ADB" push "$f" "$R/$f" >/dev/null
done
"$ADB" shell "sh $R/split.sh check"
[ "$MODE" = apply ] || { echo "(check only, nothing written)"; exit 0; }

echo
echo "This rewrites the partition table: userdata 221.6 GiB -> 189.6 GiB, new unixnu 32 GiB."
echo "userdata must be formatted in TWRP afterwards. Type exactly:"
echo "  $CONFIRM"
read -r -p "> " typed
[ "$typed" = "$CONFIRM" ] || { echo "confirmation mismatch; nothing written"; exit 1; }
"$ADB" shell "sh $R/split.sh apply '$CONFIRM'"

"$ADB" exec-out "dd if=/dev/block/sda bs=4096 count=6 2>/dev/null" > /tmp/fx2-primary.read
"$ADB" exec-out "dd if=/dev/block/sda bs=4096 skip=60715003 count=5 2>/dev/null" > /tmp/fx2-backup.read
cmp -s /tmp/fx2-primary.read gpt-primary.after && cmp -s /tmp/fx2-backup.read gpt-backup.after \
  && echo "HOST READBACK OK" || { echo "HOST READBACK MISMATCH - do not reboot, send me the output"; exit 1; }
