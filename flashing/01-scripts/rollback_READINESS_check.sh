#!/bin/bash
# ==============================================================================
# OPPO Find X2 Pro (PDEM30 / kona / SM8250) - 阶段 5 刷机回退保障集
# 本脚本【只读】核验所有回退资产是否完整就位，不写手机、不刷任何分区。
# 只有本脚本全绿 + 用户明确确认，才允许进入阶段 5 破坏性刷机。
# ==============================================================================
set -u

ROOT=/Volumes/rain-shen/oppo/HakiOS-FindX2Pro
COLD=$ROOT/02-设备资料/真机只读采集/冷备份
A17=/Volumes/rain-shen/oppo/A17-FindX2Pro-最终归档/正式版刷机包/images
FB=/Volumes/rain-shen/oppo/platform-tools/fastboot
ADB=/Volumes/rain-shen/oppo/platform-tools/adb

PASS=0; FAIL=0
ok(){ echo "  ✓ $*"; PASS=$((PASS+1)); }
bad(){ echo "  ✗ $*"; FAIL=$((FAIL+1)); }

echo "===== 1. 关键分区冷备份 (18 个) ====="
need=(persist ocdt modemst1 modemst2 fsg fsc oplusdycnvbk oplusstanvbk \
      oplusreserve1 oplusreserve2 boot recovery dtbo vbmeta vbmeta_system \
      vbmeta_vendor misc metadata)
for p in "${need[@]}"; do
    if [ -s "$COLD/$p.img" ]; then ok "$p.img ($(stat -f%z "$COLD/$p.img") B)"; else bad "$p.img 缺失"; fi
done

echo "===== 2. 主备 GPT 备份 ====="
for g in sda_gpt_primary.bin sda_gpt_backup.bin; do
    if [ -s "$COLD/$g" ]; then ok "$g"; else bad "$g 缺失"; fi
done
if [ -s "$COLD/SHA256SUMS.txt" ]; then ok "冷备份 SHA256SUMS.txt"; else bad "冷备份校验清单缺失"; fi

echo "===== 3. 冷备份哈希复核 ====="
( cd "$COLD" && shasum -a 256 -c SHA256SUMS.txt >/dev/null 2>&1 ) \
    && ok "18 分区 + GPT 哈希全部匹配" || bad "冷备份哈希不匹配！"

echo "===== 4. A17 回退 ROM ====="
for f in boot_permissive.img a17_system_m32.img a17_system_ext.img; do
    if [ -s "$A17/$f" ]; then ok "$f"; else bad "$f 缺失"; fi
done
( cd "$A17" && shasum -a 256 -c SHA256SUMS.txt >/dev/null 2>&1 ) \
    && ok "A17 ROM 三镜像哈希全部匹配" || bad "A17 ROM 哈希不匹配！"

echo "===== 5. dual_sys 无损切片工具链 ====="
DS=$ROOT/01-参考源码/UniXNU/scripts/dual_sys
[ -x "$DS/f2fs-shrink" ] && ok "f2fs-shrink (aarch64 静态可执行)" || bad "f2fs-shrink 缺失"
[ -f "$DS/partition.py" ] && ok "partition.py (含 GPT before/after 双备份)" || bad "partition.py 缺失"
[ -f "$DS/twrp.sh" ] && ok "twrp.sh (check/apply 双模式)" || bad "twrp.sh 缺失"

echo "===== 6. 工具链 ====="
[ -x "$FB" ] && ok "fastboot" || bad "fastboot 缺失"
[ -x "$ADB" ] && ok "adb" || bad "adb 缺失"

echo "===== 7. 设备当前状态（只读）====="
$ADB devices 2>/dev/null | grep -q "device$" && ok "ADB 设备在线" || echo "  · ADB 无设备（可能处于 fastboot/关机）"
$FB devices 2>/dev/null | grep -q "fastboot$" && ok "Fastboot 设备在线" || echo "  · Fastboot 无设备"

echo ""
echo "=================================================="
echo "结果: PASS=$PASS  FAIL=$FAIL"
if [ $FAIL -eq 0 ]; then
    echo "★★★ 回退保障集全绿：可进入阶段 5 决策点（仍需用户明确确认）"
else
    echo "⚠️ 存在 FAIL 项：禁止进入阶段 5，先补齐回退资产"
fi
echo "=================================================="
