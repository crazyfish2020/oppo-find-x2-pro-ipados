#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# OPPO Find X2 Pro 双系统安全刷写脚本（仅写 sda12 / unixnu，绝不触碰 userdata / boot）
# 用法：
#   ./03_flash_unixnu_safe.sh [桌面boot镜像路径]
# ==============================================================================

BASE="/Volumes/rain-shen/oppo/HakiOS-FindX2Pro"
ROOT_IMG="$BASE/01-参考源码/UniXNU/out/findx2pro/ipados-17.7.11-21H461/findx2pro/userdata/userdata-root.img"
EXPECTED_SHA="fd43ee7035ce185ce4215ac93fdc006fd784a54b3b7442e21457c226cbe03093"
BOOT_IMG="${1:-}"

echo "=== [安全门禁 1/3] 校验 userdata-root.img 完整性 (8.7 GiB) ==="
if [[ ! -f "$ROOT_IMG" ]]; then
  echo "错误：未找到 $ROOT_IMG" >&2
  exit 1
fi
ACTUAL_SHA="$(shasum -a 256 "$ROOT_IMG" | awk '{print $1}')"
if [[ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]]; then
  echo "错误：userdata-root.img SHA256 不匹配！" >&2
  echo "  期望: $EXPECTED_SHA" >&2
  echo "  实际: $ACTUAL_SHA" >&2
  exit 1
fi
echo "  PASS: SHA256 核验通过 ($ACTUAL_SHA)"

echo "=== [安全门禁 2/3] 检测 Fastboot 设备与 unixnu 分区 ==="
FASTBOOT_OUT="$(fastboot devices)"
if [[ -z "$FASTBOOT_OUT" ]]; then
  echo "错误：未检测到处于 Fastboot 模式的手机。请先进入 Fastboot。" >&2
  exit 1
fi
echo "  已连接设备：$FASTBOOT_OUT"

UNIXNU_SIZE="$(fastboot getvar partition-size:unixnu 2>&1 | awk -F': ' '/partition-size:unixnu/{print $2}' | tr -d '\r')"
if [[ -z "$UNIXNU_SIZE" ]]; then
  echo "错误：设备上未找到 unixnu 分区（sda12）！为保护 Android userdata，脚本已中止。" >&2
  exit 1
fi
echo "  PASS: 检测到目标分区 unixnu，大小 = $UNIXNU_SIZE"
echo "  [红线确认] 本脚本绝不会对 userdata (sda11)、boot、recovery 执行任何写操作。"

echo "=== [安全门禁 3/3] 人工二次确认 ==="
echo "即将把 8.7 GiB 的 iPadOS 17.7.11 根文件系统写入分区: unixnu"
read -r -p "请输入 FLASH_UNIXNU_ONLY 确认刷写（其他任意输入取消）: " CONFIRM
if [[ "$CONFIRM" != "FLASH_UNIXNU_ONLY" ]]; then
  echo "已取消刷写。"
  exit 0
fi

echo "开始刷写 unixnu（约需 1-3 分钟，请勿断开数据线）..."
fastboot flash unixnu "$ROOT_IMG"
echo "unixnu 刷写完成！"

if [[ -n "$BOOT_IMG" ]]; then
  if [[ ! -f "$BOOT_IMG" ]]; then
    echo "错误：指定的 boot 镜像不存在：$BOOT_IMG" >&2
    exit 1
  fi
  echo "使用 RAM-only 模式临时引导（不改写 boot 分区）：fastboot boot $BOOT_IMG"
  fastboot boot "$BOOT_IMG"
else
  echo "未指定 boot 镜像；如需临时启动，请手动执行：fastboot boot <你的boot.img>"
fi
