#!/system/bin/sh
# Find X2 Pro (23e4fe6c) - split the tail of an EMPTY userdata into "unixnu".
# No F2FS shrink: userdata no longer holds Android data and MUST be formatted
# in TWRP afterwards. Mirrors UniXNU scripts/dual_sys/twrp.sh write order:
# backup GPT first, read back, then primary GPT, read back.
set -eu
cd "$(dirname "$0")"
stop() { echo "STOP: $*" >&2; exit 1; }

DISK=/dev/block/sda
RAW=/dev/block/sda11
SECTOR=4096
DISK_BYTES=248688672768
BACKUP_LBA=60715003
PRIMARY_BLOCKS=6
BACKUP_BLOCKS=5
OLD_BYTES=237965881344
USER_START_512=20942912
SERIAL_WANT=23e4fe6c
CONFIRM="23e4fe6c unixnu 34359738368"

[ "$(id -u)" = 0 ] || stop 'root recovery required'
[ -n "$(getprop ro.twrp.version)" ] || stop 'TWRP required'
[ "$(getprop sys.boot_completed)" != 1 ] || stop 'Android is running'
for c in sha256sum cmp dd blockdev readlink sync umount grep; do
    command -v "$c" >/dev/null || stop "missing command: $c"
done
sha256sum -c SHA256SUMS >/dev/null || stop 'bundle changed or upload incomplete'
serial=$(getprop ro.serialno); [ -n "$serial" ] || serial=$(getprop ro.boot.serialno)
[ "$serial" = "$SERIAL_WANT" ] || stop "wrong device: $serial"
[ "$(readlink -f /dev/block/by-name/userdata)" = "$RAW" ] || stop 'userdata path changed'
[ ! -e /dev/block/by-name/unixnu ] || stop 'unixnu already exists'
[ "$(blockdev --getsize64 $DISK)" = "$DISK_BYTES" ] || stop 'disk size changed'
[ "$(blockdev --getss $DISK)" = "$SECTOR" ] || stop 'sector size changed'
[ "$(blockdev --getsize64 $RAW)" = "$OLD_BYTES" ] || stop 'userdata size changed'
[ "$(cat /sys/class/block/sda11/start)" = "$USER_START_512" ] || stop 'userdata start changed'
echo "device OK: serial=$serial kernel=$(uname -r) twrp=$(getprop ro.twrp.version)"

compare_gpt() {
    dd if=$DISK of=primary.read bs=$SECTOR count=$PRIMARY_BLOCKS 2>/dev/null
    dd if=$DISK of=backup.read bs=$SECTOR skip=$BACKUP_LBA count=$BACKUP_BLOCKS 2>/dev/null
    cmp -s primary.read "gpt-primary.$1" || stop "primary GPT is not the expected '$1' copy"
    cmp -s backup.read "gpt-backup.$1" || stop "backup GPT is not the expected '$1' copy"
}
userdata_offline() {
    if grep -qE '^/dev/block/(sda11|by-name/userdata) | /data ' /proc/mounts; then
        umount /data 2>/dev/null || true
    fi
    grep -qE '^/dev/block/(sda11|by-name/userdata) ' /proc/mounts && stop 'userdata still mounted; unmount Data in TWRP first'
    [ -z "$(ls /sys/class/block/sda11/holders 2>/dev/null)" ] || stop 'a device-mapper layer sits on userdata; reboot TWRP without decrypting'
    return 0
}

case "${1:-check}" in
  check)
    compare_gpt before
    userdata_offline
    echo 'CHECK OK: GPT is the original 11-partition layout, userdata offline. Nothing written.'
    exit 0 ;;
  apply)
    [ "${2:-}" = "$CONFIRM" ] || stop 'confirmation phrase mismatch; nothing written'
    ;;
  *) stop 'usage: sh split.sh check | apply "23e4fe6c unixnu 34359738368"' ;;
esac

mkdir /tmp/unixnu-split.lock 2>/dev/null || stop 'an apply already ran in this recovery session'
compare_gpt before
userdata_offline
echo 'writing backup GPT' > stage
dd if=gpt-backup.after of=$DISK bs=$SECTOR seek=$BACKUP_LBA conv=notrunc 2>/dev/null
sync
dd if=$DISK of=backup.read bs=$SECTOR skip=$BACKUP_LBA count=$BACKUP_BLOCKS 2>/dev/null
cmp -s backup.read gpt-backup.after || stop 'backup GPT readback failed; DO NOT REBOOT, send me this output'
echo 'backup verified; writing primary GPT' > stage
dd if=gpt-primary.after of=$DISK bs=$SECTOR conv=notrunc 2>/dev/null
sync
compare_gpt after
echo 'GPT complete and read back' > stage
echo 'DONE: both GPT copies written and verified.'
echo 'NEXT: reboot to recovery, then Wipe > Format Data (type yes), and wipe Cache.'
