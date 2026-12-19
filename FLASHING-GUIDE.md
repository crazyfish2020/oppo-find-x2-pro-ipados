# OPPO Find X2 Pro（PDEM30 / SM8250）刷机与分区指南

> 配套文档：`HANDOFF-ANTIGRAVITY-2026-12-19.md`（移植交接报告）
> 本文件把"怎么刷机 + 分区布局"从项目内部调研文档中抽出，汇总为一页可执行的指南。
> 所有数字均来自本机真机只读采集与实测记录，非推断。

---

## 0. 设备标识与安全红线（务必先读）

### 设备身份
| 项 | 值 |
|---|---|
| 机型 | OPPO Find X2 Pro（`PDEM30` / `OP4A7A`） |
| SoC | Qualcomm Snapdragon 865（SM8250 / `kona`），12 GB RAM |
| 分区布局 | A-only（无 `_a`/`_b` 双槽） |
| Bootloader | 已解锁（`unlocked: yes`；adb 里的 locked/green 是 Magisk 伪装） |
| USB | 序列号 `23e4fe6c`，Fastboot VID:PID `18d1:d00d` |
| 屏幕 | 1440×3168 OLED（A-only 分区布局） |
| 设备树 | `oplus,dtsi_no=0x4a7a` → DTBO overlay **#23**；`qcom,board-id=0x10008` |

### 不可违反的硬性红线
1. `sda11`（`userdata`）保存用户的安卓主系统（OnePlus 8T `KB2000` ROM）和个人数据，**只读勿动**。
2. **严禁**对 `userdata`(`sda11`)、`boot`、`recovery`、`dtbo`、`vbmeta` 执行 `flash` / `erase` / `format` / 任何写入。
3. 所有内核/镜像验证必须采用纯内存 `fastboot boot`（不刷写任何分区），并显式指定序列号：
   ```bash
   /Volumes/rain-shen/oppo/platform-tools/fastboot -s 23e4fe6c boot <boot.img>
   ```
4. 专供 iOS/iPadOS 测试的**唯一**可写根分区是 `sda12`（`unixnu`，32 GiB）。
5. **无 9008 救砖链路**：OPPO/OnePlus/realme 的 EDL 9008 需厂商签名 firehose loader + digest + sig，高通 Secure Boot 拒绝未签名代码，OPPO 签名 loader 闭源专有。这是厂商锁，非技术问题——最坏情况（boot/recovery 损坏）无法软件救回。因我们从不碰 boot/recovery，设备始终能进 fastboot/TWRP。

---

## 1. 分区布局

### 1.1 物理磁盘
- 设备节点：`/dev/block/sda`
- 总容量：`248,688,672,768` B（约 231.6 GiB）
- 逻辑扇区：512 B；GPT 备份块读写块大小：4096 B

### 1.2 当前 12 分区布局（dual_sys 切分后，2026-11-25 完成并读回校验）

| # | 分区 | 节点 | 大小 | 起始（512B 扇区） | 用途 |
|---|---|---|---|---|---|
| 10 | `super` | sda10 | 9.25 GiB | — | Android 动态分区 |
| **11** | **`userdata`** | **sda11** | **203,605,114,880 B（189.62 GiB）** | **20942912** | **Android 主系统 + 个人数据，只读勿动** |
| **12** | **`unixnu`** | **sda12** | **34,359,738,368 B（32 GiB）** | **418609152**（= LBA 52326144 × 8） | **iOS/iPadOS 测试根分区，唯一可写目标** |

> 注：系统「设置」里 `unixnu` 显示约 3 GB 可写容量，是因为 `/private/var` Data 卷当前挂在 3 GiB `NativeRamBlock` 内存盘上，并非分区只有 3 GB。

**切分前**（原始 11 分区）：`userdata` 为 LBA `2617864..60715002`、221.62 GiB、原始 `237,965,881,344` B。切分操作把尾部 32 GiB 划给 `unixnu`，`userdata` 缩到 189.62 GiB，前 10 个分区和 `userdata` 的 GUID 全部未改，`boot`/`recovery`/`bootloader` 未碰。

### 1.3 关键校准/启动分区冷备份清单（18 个，SHA-256 见 `冷备份/SHA256SUMS.txt`）

| 分区 | 大小 | 分区 | 大小 |
|---|---|---|---|
| `persist` | 32 MB | `boot` | 96 MB |
| `ocdt` | 128 KB | `recovery` | 128 MB |
| `modemst1` | 2 MB | `dtbo` | 24 MB |
| `modemst2` | 2 MB | `vbmeta` | 64 KB |
| `fsg` | 2 MB | `vbmeta_system` | 64 KB |
| `fsc` | 128 KB | `vbmeta_vendor` | 64 KB |
| `oplusdycnvbk` | 20 MB | `misc` | 1 MB |
| `oplusstanvbk` | 20 MB | `metadata` | 16 MB |
| `oplusreserve1` | 8 MB | | |
| `oplusreserve2` | 128 MB | | |

另存主备 GPT 四份：`sda_gpt_primary.bin` / `sda_gpt_backup.bin` / `sda_gpt_4k.bin` / `sda_primary_gpt.bin`。

---

## 2. 刷机方法

### 2.1 当前正确路径（dual_sys 已完成）—— 写 `unixnu`

两个独立镜像，落点不同：

| 镜像 | 大小 | 内容 | 落点 |
|---|---|---|---|
| `boot*.img`（引导镜像） | 1.5 MB ~ 195 MB | BootShim + UEFI FD + kernel + payload | 每次 `fastboot boot` 临时进 RAM，断电即失 |
| `userdata-root.img`（根卷） | 8.7 GiB | iPadOS 17.7.11 APFS 根卷 | **写入 `unixnu`（sda12）** |

**标准刷写脚本**（`03-产物/2026-12-13-desktop-prep/03_flash_unixnu_safe.sh`）含三道安全门禁：
1. 校验 `userdata-root.img` SHA-256（期望 `fd43ee7035ce185ce4215ac93fdc006fd784a54b3b7442e21457c226cbe03093`）；
2. 检测 fastboot 设备与 `unixnu` 分区存在；
3. 人工二次确认——必须输入 `FLASH_UNIXNU_ONLY` 才继续。

核心命令：
```bash
# 1) 写根卷到 unixnu（唯一可写目标）
fastboot -s 23e4fe6c flash unixnu userdata-root.img

# 2) RAM-only 临时引导（不改写 boot 分区）
fastboot -s 23e4fe6c boot <boot.img>
```

最新桌面版引导镜像：
- 路径：`03-产物/2026-12-13-desktop-prep/boot-findx2pro-desktop-gop.img`
- 大小：12.23 MiB
- SHA-256：`d425c32b33fad1aba4884b699d50531de7b124fcf720b8763334c50fb9a735b3`
- 关键 boot-args：`armcpu-edge=1 sheng-cpufreq=3 sheng-cpufreq-cap=2000 sheng-battery=1 sm8250-gpu-ro=1 sm8250-gpu-alioth=12`

### 2.2 标准操作流程（SOP）

1. **前置**：设备电量 >60%；核对序列号 `23e4fe6c`；校验镜像 SHA-256；确认 `fastboot getvar product = kona` 稳定。
2. 电脑侧 `adb reboot bootloader` 进入 fastboot。
3. 确认 `unixnu` 分区存在：`fastboot getvar partition-size:unixnu`。
4. 执行 `fastboot flash unixnu userdata-root.img`（约 1–3 分钟，勿断线）。
5. 执行 `fastboot boot <boot.img>`（RAM-only）→ 进 UniXNU 菜单 → 点启动项 → 应见 iPadOS 桌面。
6. **验收判据**：菜单启动项不再显示感叹号 / "no system"，能进 iPadOS 桌面 = 成功；若仍 no system，是根卷 UUID/挂载问题，抓内核日志定位，不硬试。

### 2.3 历史路径（切分前 userdata-only）—— 已废弃 / 封锁

> `05-刷机/flash-userdata-retry.sh` 已在开头加 `BLOCKED` 并直接 `exit 1`。

切分前曾计划把 root 文件系统写进 `userdata`：`make-android-sparse.py` 转 sparse → `fastboot flash userdata userdata-root.sparse.img`。**dual_sys 切分后 `userdata` 已成为 Android 数据分区，再往这里刷会覆盖 Android。任何 HakiOS 刷机命令都必须写 `unixnu`。**

### 2.4 零写入验证（最早阶段 / 安全回退验证）

仅 `fastboot getvar` + `fastboot boot` + `fastboot reboot`，绝不 flash/erase/写分区。已验证 `fastboot boot` 可 `Booting OKAY` 并稳定驻留 >180 秒，UniXNU 图形启动菜单成功呈现（完整引导链 XBL→ABL→BootShim→UEFI→UniXNU.efi 全线打通）。

---

## 3. dual_sys 切分区（已完成，保留撤销方法）

### 3.1 已执行内容
- 脚本：`05-刷机/dual-sys-gpt/run-split.sh`（Mac 端）+ `split.sh`（TWRP 内运行）。
- 写入顺序：先写备表 → 读回比对 → 再写主表 → 读回比对 → 电脑端再读回比对一次。
- 前置检查全通过：序列号 `23e4fe6c`、内核 `4.19.157-perf+`、TWRP `3.7.1_12-Color597-V2.0`、主备表与原表逐字节一致、`userdata` 未挂载。
- 采用 `split.sh check`（只读检查）与 `split.sh apply "23e4fe6c unixnu 34359738368"`（确认后写入）双模式。

### 3.2 撤销（写回原始 11 分区 GPT）
把 `gpt-backup.before` 和 `gpt-primary.before` 按同样顺序写回：
```bash
# 备表：LBA 60715003，共 5 块，块大小 4096
dd if=gpt-backup.before of=/dev/block/sda bs=4096 seek=60715003 conv=notrunc
# 主表：LBA 0，共 6 块，块大小 4096
dd if=gpt-primary.before of=/dev/block/sda bs=4096 conv=notrunc
```
之后需在 TWRP 里重新格式化 Data。

---

## 4. 回退到 Android（A17）

1. 若处于 dual_sys 状态，先按 §3.2 写回原始 GPT，再在 TWRP 里 `Wipe > Format Data`（输入 `yes`）并 wipe Cache。
2. 用 `flash-a17.sh` 恢复 `boot` / `system` / `system_ext`（真机验证过成功，SHA-256 全 OK）。
3. **注意：userdata 数据不可恢复**——`flash-a17.sh` 只恢复 boot/system/system_ext，救不回被覆盖的 userdata 数据。

---

## 5. 构建 / 恢复所需本地路径

| 项 | 路径 |
|---|---|
| Platform Tools | `/Volumes/rain-shen/oppo/platform-tools/fastboot` |
| UniXNU 源码 | `01-参考源码/UniXNU/` |
| HakiOS SM8250 参考库（一加 8，iOS 16.5） | `01-参考源码/instantnoodle-xnu/` |
| 设备资料 / DTBO | `02-设备资料/`（`dtbo-full.json`、`固件清单.md`） |
| 冷备份 | `02-设备资料/真机只读采集/冷备份/` |
| dual_sys 工具链与 GPT 备份 | `05-刷机/dual-sys-gpt/` |
| 安全刷写脚本 | `03-产物/2026-12-13-desktop-prep/03_flash_unixnu_safe.sh` |
| 最新引导镜像 | `03-产物/2026-12-13-desktop-prep/boot-findx2pro-desktop-gop.img` |

### 本机工具链缺口
当前 Mac（M1 Pro）**尚未安装** Xcode `iphoneos` SDK、Rust/Cargo、Meson。若需从源码编译用户态 iOS dylib（如 `libhackios-media.dylib`、`NativeAdrenoMetal.bundle`），需先补齐工具链，或使用 Docker/Linux 构建容器。
