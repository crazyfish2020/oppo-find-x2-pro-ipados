#!/bin/bash
# ==============================================================================
# OPPO Find X2 Pro (PDEM30 / OP4A7A / kona)
# 阶段 4: 关键分区冷备份脚本 (全流式零写入手机闪存)
# 通过 adb exec-out su -c dd 将分区二进制直接流式写入宿主机本地磁盘，
# 手机端 0 字节写入，完全避免破坏或污染 /sdcard 或本地存储。
# ==============================================================================

ADB=/Volumes/rain-shen/oppo/platform-tools/adb
DEST_DIR="$(cd "$(dirname "$0")" && pwd)"
LOG_FILE="$DEST_DIR/backup.log"

log() {
    echo "[$(date '+%F %T')] $*" | tee -a "$LOG_FILE"
}

PARTITIONS=(
    "persist"          # 32MB  WiFi/BT MAC, 指纹校准, 传感器校准
    "ocdt"             # 128KB OPPO 定制设备树, 硬件工程参数
    "modemst1"         # 2MB   高通基带 NV 存储 1 (IMEI, RF 校准)
    "modemst2"         # 2MB   高通基带 NV 存储 2 (IMEI, RF 校准)
    "fsg"              # 2MB   Golden EFS 黄金镜像
    "fsc"              # 128KB EFS Cookie
    "oplusdycnvbk"     # 20MB  OPPO 动态 NV 备份
    "oplusstanvbk"     # 20MB  OPPO 静态 NV 备份
    "oplusreserve1"    # 8MB   OPPO 工厂校准参数 1
    "oplusreserve2"    # 128MB OPPO 工厂校准参数 2
    "boot"             # 96MB  原厂内核与 ramdisk
    "recovery"         # 100MB TWRP Recovery
    "dtbo"             # 24MB  原厂设备树覆盖
    "vbmeta"           # 64KB  AVB 校验元数据
    "vbmeta_system"    # 64KB  System AVB 校验
    "vbmeta_vendor"    # 64KB  Vendor AVB 校验
    "misc"             # 1MB   BCB 引导参数
    "metadata"         # 16MB  FBE 加密元数据
)

log "================================================================="
log "阶段 4: 开始真机关键校准与启动分区流式冷备份"
log "目标目录: $DEST_DIR"
log "================================================================="

# 1. 检查 ADB 与 root 状态
if ! $ADB devices | grep -q "device$"; then
    log "错误: 未检测到处于正常系统的 adb 设备！请确保手机已开机并授权 USB 调试。"
    exit 1
fi

ID_TEST=$($ADB shell "su -c 'id'" 2>&1)
if ! echo "$ID_TEST" | grep -q "uid=0(root)"; then
    log "错误: 无法获取 root 权限: $ID_TEST"
    exit 1
fi
log "ADB 连接正常，且具备 root (uid=0) 权限。"

# 2. 逐一分区备份
FAIL_COUNT=0
for part in "${PARTITIONS[@]}"; do
    out_file="$DEST_DIR/${part}.img"
    log "正在流式备份分区 [$part] -> ${out_file}..."
    
    $ADB exec-out "su -c 'dd if=/dev/block/by-name/$part 2>/dev/null'" > "$out_file"
    
    if [ ! -s "$out_file" ]; then
        log "警告: 分区 [$part] 备份文件为空！"
        FAIL_COUNT=$((FAIL_COUNT + 1))
    else
        sz=$(wc -c < "$out_file" | tr -d ' ')
        log "分区 [$part] 备份成功 (大小: $sz 字节)"
    fi
done

# 3. 生成 SHA-256 校验清单
log "正在计算所有备份分区的 SHA-256 校验和..."
cd "$DEST_DIR"
shasum -a 256 *.img > SHA256SUMS.txt
log "SHA256SUMS.txt 已生成。"

if [ $FAIL_COUNT -eq 0 ]; then
    log "★★★ 阶段 4: 全部 15 个关键分区冷备份完成，校验清单建立！"
else
    log "部分分区备份出现异常，请检查 log 文件！"
fi
