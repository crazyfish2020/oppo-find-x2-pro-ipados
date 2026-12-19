#!/usr/bin/env bash
set -euo pipefail

# 宿主机 Mac 运行（需 hdiutil，macOS 27 自定义挂载点被禁，故用适配版脚本）。
# 原件备份为 .orig；适配器 make-data-seed-macos27.py 从官方 make-data-seed.py 派生，
# 仅改两处：ROOT 指向官方树、attach 用系统默认挂载点。
BASE="/Volumes/rain-shen/oppo/HakiOS-FindX2Pro"
UNIXNU="$BASE/01-参考源码/UniXNU"
OUT_DIR="$BASE/03-产物/2026-12-13-desktop-prep"
OUT_DBR="$OUT_DIR/data-seed-3g-skipsetup.dbr"
DMG="$UNIXNU/out/ipsw/21H461/044-76040-038.dmg"
PY=/opt/homebrew/bin/python3.13
ADAPTER="$OUT_DIR/make-data-seed-macos27.py"

echo "[1/4] 检查前置资产..."
test -f "$ADAPTER"
test -f "$UNIXNU/scripts/seed-data-grow.py"
test -f "$DMG"
test -x "$PY"

echo "[2/4] 只读挂载 IPSW OS DMG..."
MOUNT=$("$PY" - "$DMG" <<'PYEOF'
import plistlib, subprocess, sys
dmg = sys.argv[1]
try:
    pl = plistlib.loads(subprocess.check_output(
        ['hdiutil', 'attach', '-readonly', '-nobrowse', '-noverify', '-plist', dmg]))
except subprocess.CalledProcessError:
    info = plistlib.loads(subprocess.check_output(['hdiutil', 'info', '-plist']))
    mp = None
    for img in info.get('images', []):
        for ent in img.get('system-entities', []):
            m = ent.get('mount-point')
            if m and 'DawnUpdate' in m:
                mp = m; break
        if mp: break
    if not mp:
        raise SystemExit('cannot attach or find existing OS mount for: ' + dmg)
    print(mp)
else:
    for ent in pl['system-entities']:
        if ent.get('mount-point'):
            print(ent['mount-point']); break
PYEOF
)
echo "      OS_MOUNT=$MOUNT"
test -f "$MOUNT/sbin/launchd" || { echo "错误: $MOUNT 不是合法 OS 卷(无 sbin/launchd)"; exit 1; }

echo "[3/4] 生成 3 GiB --skip-setup Data Seed -> $OUT_DBR ..."
if [ -e "$OUT_DBR" ]; then
  echo "      产物已存在，跳过生成（seed 脚本拒绝覆盖已有安装 seed）"
else
  "$PY" "$ADAPTER" "$MOUNT" "$OUT_DBR" --gib 3 --build 21H461 --skip-setup
fi

echo "[4/4] 卸载 OS DMG 并校验产物..."
hdiutil detach "$MOUNT" >/dev/null 2>&1 || diskutil image detach "$MOUNT" >/dev/null 2>&1 || true
ls -lh "$OUT_DBR"
shasum -a 256 "$OUT_DBR"
echo "完成！记录上方 APFS Data Volume UUID，填入桌面版 payload 配置。"
