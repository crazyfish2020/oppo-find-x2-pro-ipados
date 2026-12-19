#!/bin/bash
# >>> BLOCKED 2026-11-26 (AWS Quick): userdata is now the ANDROID data partition (189.6 GiB). Flashing HakiOS here
# >>> would wipe Android. HakiOS root belongs in the 32 GiB `unixnu` partition (sda12). Remove these 3 lines only
# >>> after editing the target partition AND getting the user's explicit OK.
echo "BLOCKED: userdata is Android's now; HakiOS goes to unixnu. See 00-调研/2026-11-25-阶段5-dualSys切分区完成记录.md"; exit 1
# 自动重试刷 userdata：链路抖动导致 usb_write e00002ed 时，自动切回 recovery 再重来。
# 镜像用本地盘副本（读取快）。每轮完整刷 sparse（幂等：已写入的片重复写无害）。
# 成功判据：日志出现 "Fastboot Flash Done" / "Finished. Total time" 且无 FAILED。
set -u
IMG="/Users/skeletondie/WorkBuddy/2026-11-22-22-07-11/userdata-root.sparse.img"
LOG="/Users/skeletondie/WorkBuddy/2026-11-22-22-07-11/flash-retry.log"
MAX=15
: > "$LOG"
say(){ echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG"; }

wait_fastboot(){
  for i in $(seq 1 40); do
    timeout 2 fastboot getvar product 2>&1 | grep -qi 'kona' && return 0
  done
  return 1
}
go_fastboot(){
  # 从 recovery/android 切到 fastboot
  adb reboot bootloader >/dev/null 2>&1
  wait_fastboot
}

for round in $(seq 1 $MAX); do
  say "=== ROUND $round ==="
  if ! timeout 3 fastboot getvar product 2>&1 | grep -qi kona; then
    say "not in fastboot, switching..."
    go_fastboot || { say "cannot reach fastboot; retry"; sleep 3; continue; }
  fi
  say "fastboot OK, flashing..."
  timeout 300 fastboot flash userdata "$IMG" >>"$LOG" 2>&1
  rc=$?
  if [ $rc -eq 0 ] && grep -q 'Finished' "$LOG"; then
    say "FLASH SUCCESS round=$round"
    echo "SUCCESS" > /Users/skeletondie/WorkBuddy/2026-11-22-22-07-11/flash-result.txt
    exit 0
  fi
  say "round $round failed rc=$rc, last lines:"
  tail -4 "$LOG" | tee -a "$LOG"
  echo "ROUND $round attempt: $(date +%H:%M:%S)" >> /Users/skeletondie/WorkBuddy/2026-11-22-22-07-11/flash-progress.txt
  # 链路断了会自动回 recovery/android；等它稳定再切
  sleep 5
done
say "ALL ROUNDS FAILED"
echo "FAILED" > /Users/skeletondie/WorkBuddy/2026-11-22-22-07-11/flash-result.txt
exit 1
