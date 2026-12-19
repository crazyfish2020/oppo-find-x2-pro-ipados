#!/usr/bin/env bash
set -euo pipefail

ROOT="/Volumes/rain-shen/oppo/HakiOS-FindX2Pro"
UNIXNU="$ROOT/01-参考源码/UniXNU"
OUT_DIR="$ROOT/03-产物/2026-12-13-desktop-prep"
STAGE="$UNIXNU/out/findx2pro/ipados-17.7.11-21H461/findx2pro/payload/stage/EFI/UniXNU"
SRC_DBR="$OUT_DIR/data-seed-3g-skipsetup.dbr"
DST_DBR="$OUT_DIR/data-seed-3g-skipsetup-noautodim-zh.dbr"
PY="${PY:-python3}"

echo "[1/3] 解包 3 GiB Data 种子并预置简体中文 + 拼音键盘 + 防熄屏偏好..."
"$PY" - "$SRC_DBR" "$DST_DBR" "$UNIXNU" << 'PYEOF'
import plistlib, subprocess, sys, tempfile
from pathlib import Path

src_dbr = Path(sys.argv[1])
dst_dbr = Path(sys.argv[2])
unixnu = Path(sys.argv[3])
sys.path.insert(0, str(unixnu / "drivers/DarwinBoot/Test"))
import packed_ramdisk

blob = src_dbr.read_bytes()
logical, extents = packed_ramdisk.regions(blob)
print(f"Loaded {src_dbr.name}: logical={logical // (1024*1024)} MiB, extents={len(extents)}")

with tempfile.TemporaryDirectory(prefix="zh-cn-", dir=dst_dbr.parent) as td:
    raw = Path(td) / "data.img"
    with raw.open("wb") as f:
        f.truncate(logical)
        for off, data in extents:
            f.seek(off)
            f.write(data)

    att = plistlib.loads(subprocess.check_output(
        ["hdiutil", "attach", "-imagekey", "diskimage-class=CRawDiskImage",
         "-nobrowse", "-owners", "off", "-plist", str(raw)]
    ))
    dev = None
    mp = None
    for ent in att["system-entities"]:
        if ent.get("mount-point"):
            mp = Path(ent["mount-point"])
        if ent.get("dev-entry") and dev is None:
            dev = ent["dev-entry"]
    assert dev and mp, f"Failed to mount {raw}: {att}"
    print(f"Mounted Data seed at {mp} ({dev})")

    try:
        for home in ("mobile", "root"):
            prefs = mp / home / "Library/Preferences"
            prefs.mkdir(parents=True, exist_ok=True)

            # 1. 防息屏 + 禁用看门狗
            sb_path = prefs / "com.apple.springboard.plist"
            sb = plistlib.loads(sb_path.read_bytes()) if sb_path.exists() else {}
            sb.update({
                "BKNoWatchdogs": True,
                "MCForceShowCloudConfigurationUI": False,
                "SBDisableAutoDim": True,
                "SBDontDimOrLockOnAC": True,
                "SBDisableIdleSleep": True,
                "SBDimScreen": False,
            })
            sb_path.write_bytes(plistlib.dumps(sb, fmt=plistlib.FMT_BINARY))

            # 2. 预置简体中文 + 中国地区 + 简体拼音键盘（避免在设置内切换语言重启 SpringBoard 卡死）
            gp_path = prefs / ".GlobalPreferences.plist"
            gp = plistlib.loads(gp_path.read_bytes()) if gp_path.exists() else {}
            gp.update({
                "AppleLanguages": ["zh-Hans-CN", "en-US"],
                "AppleLocale": "zh_CN",
                "AppleKeyboards": [
                    "zh_Hans-Pinyin@sw=Pinyin-Simplified;hw=Automatic",
                    "en_US@sw=QWERTY;hw=Automatic",
                ],
                "AppleKeyboardsExpanded": 1,
                "AppleMeasurementUnits": "Centimeters",
                "AppleMetricUnits": True,
                "AppleTemperatureUnit": "Celsius",
            })
            gp_path.write_bytes(plistlib.dumps(gp, fmt=plistlib.FMT_BINARY))
            print(f"Updated {sb_path} and {gp_path}")
    finally:
        subprocess.run(["hdiutil", "detach", dev], check=True)

    packed_ramdisk.pack(raw, dst_dbr)
    print(f"Packed {dst_dbr} ({dst_dbr.stat().st_size} B)")
PYEOF

echo "[2/3] 替换 stage 中的 scratch-data.img..."
cp "$DST_DBR" "$STAGE/Payloads/scratch-data.img"

echo "[3/3] 重新打包 Run 17 boot-findx2pro-desktop-gop.img..."
"$PY" "$OUT_DIR/make_desktop_gop_boot.py"
shasum -a 256 "$OUT_DIR/boot-findx2pro-desktop-gop.img"
echo ""
echo "=== 完成！手机进 Fastboot 后直接运行 ==="
echo "/Volumes/rain-shen/oppo/platform-tools/fastboot boot $OUT_DIR/boot-findx2pro-desktop-gop.img"
