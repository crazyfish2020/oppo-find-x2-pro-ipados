# OPPO Find X2 Pro (PDEM30 / SM8250) iOS/iPadOS 移植交接报告

**交接日期**：2026-12-19  
**接手对象**：Antigravity  
**项目根目录**：`/Volumes/rain-shen/oppo/HakiOS-FindX2Pro`

---

## 1. 不可违反的硬性安全红线（务必最先阅读）

1. **`sda11`（`userdata`，189.62 GiB）保存着用户的安卓主系统（OnePlus 8T `KB2000` ROM）和个人数据**。
2. **严禁**对以下任何分区执行 `flash`、`erase`、`format` 或写入操作：
   - `userdata` (`sda11`)
   - `boot`
   - `recovery`
   - `dtbo`
   - `vbmeta`
3. **所有内核/镜像验证必须采用纯内存 `fastboot boot`**（不刷写任何分区），并显式指定设备序列号 `23e4fe6c`：
   ```bash
   /Volumes/rain-shen/oppo/platform-tools/fastboot -s 23e4fe6c boot <boot.img>
   ```
4. 专供 iOS/iPadOS 测试的根分区是独立划分的 **`sda12`（`unixnu`，32.00 GiB）**。

---

## 2. 目标设备硬件与分区现状（已实测核对）

- **机型**：OPPO Find X2 Pro（`PDEM30` / `OP4A7A`）
- **SoC**：Qualcomm Snapdragon 865（SM8250 / `kona`），12 GB RAM
- **屏幕**：1440×3168 OLED（A-only 分区布局）
- **触控 / 按键**：Samsung `S6SY791` 触摸屏，PM8150 电源/音量键
- **无线与基带**：Wi-Fi/BT 为 `QCA6390`；蜂窝基带为 PCIe 2 外挂 `Snapdragon X55`（SDX55）
- **音频**：SM8250 ADSP + `WCD938x` Codec
- **USB 信息**：序列号 `23e4fe6c`，Fastboot 模式 VID:PID 为 `18d1:d00d`
- **设备树**：Find X2 Pro 对应 `02-设备资料/dtbo-full.json` 中的 **overlay #23（`oplus,dtsi_no=0x4a7a`）**
- **GPT 分区核对**：
  - `sda10` (`super`)：9.25 GiB
  - `sda11` (`userdata`)：189.62 GiB（安卓主系统，**只读勿动**）
  - `sda12` (`unixnu`)：32.00 GiB（UniXNU OS Root；系统里「设置」显示的 3 GB 可写容量是因为 `/private/var` Data 卷当前挂在 3 GiB `NativeRamBlock` 内存盘上，并非分区只有 3 GB）

---

## 3. 阶段一现状：UniXNU（iPadOS 17.7.11 / `21H461`）Run 19 验证结果

### 最新可启动产物
- **镜像路径**：`/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/03-产物/2026-12-13-desktop-prep/boot-findx2pro-desktop-gop.img`
- **大小**：12.23 MiB
- **SHA-256**：`d425c32b33fad1aba4884b699d50531de7b124fcf720b8763334c50fb9a735b3`

### Run 19 已集成内容与真机表现
- **已验证可用**：
  - 正常启动进入 iPadOS 17.7.11 桌面与「设置」（免密码解锁、简体中文预配置 `scratch-data.img`）
  - 8 核 SMP、Samsung `S6SY791` 触控、PM8150 按键
  - Big-Core Edge 调度器 + SM8250 EPSS 2.0 GHz 提频（`Sm8250CpuFreq.cpp`）
  - **虚拟 100% 电池（`Sm8250VirtualBattery.cpp` / `IOPMPowerSource` / `AppleSmartBattery`）**：**真机已验证解决低电自动关机转圈问题**
  - **Adreno 650 内核驱动（`libSm8250A650.late.a`，38 个目标文件，2,304,152 B）**：已合入 Find X2 Pro 自己的 OPPO 签名 `a650_zap.elf` + `a650_gmu.bin` + `a650_sqe.fw` + `ArmSmmu4K` + `A650Gmu` + `NativeAdrenoAccelerator`（`IOAcceleratorES` 21H461 ABI 已对齐），且正常进桌面未崩溃
  - 关键 boot-args：`armcpu-edge=1 sheng-cpufreq=3 sheng-cpufreq-cap=2000 sheng-battery=1 sm8250-gpu-ro=1 sm8250-gpu-alioth=12`
- **真机仍存在的问题及根因**：
  1. **界面依然明显卡顿**：Run 19 只接了 Adreno 650 的**内核侧驱动**，`sda12` 系统分区里尚未安装用户态 **Metal-to-Adreno 桥接层**（`NativeAdrenoMetal.bundle` + Mesa Turnip `libvulkan_freedreno.dylib` + 对应 TrustCache），且未开 `sheng-fb-gpu=1`。目前 `SpringBoard` / `backboardd` 仍在用纯 CPU 软渲 1440×3168（456 万像素）单层 GOP 帧缓冲。
  2. **打开「相机」直接死机**：UniXNU 完全没有 SM8250 Titan 480 CAMSS 摄像头驱动与 `mediaserverd` 桥接层，启动原生相机时探测 `H10ISP` + 拉起 Metal 预览管线直接导致进程死锁。

---

## 4. 全外设调研结论：UniXNU vs. HakiOS (`instantnoodle-xnu`)

本地参考库 `/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/01-参考源码/instantnoodle-xnu` 是同芯片 **SM8250（OnePlus 8 `IN2010`）运行 iOS 16.5** 的成熟移植工程，与 UniXNU 对比如下：

| 子系统 | UniXNU (iPadOS 17.7.11) | HakiOS (`instantnoodle-xnu`, iOS 16.5) | Find X2 Pro 适配关键点 |
|---|---|---|---|
| **GPU & 显示** | 仅内核驱动，无用户态 Metal，单层 GOP | **完整可用**：Mesa Turnip Metal-over-Vulkan + 高通 MDP 硬件图层（90 Hz） | 复用 SM8250 Turnip；需适配 Find X2 Pro OLED 面板时序与 MDP 管线 |
| **Wi-Fi / 蓝牙** | 无驱动 | **完整可用**：QCA6390 2.4/5 GHz Wi-Fi（WPA2）+ 蓝牙控制器 | 同芯片 QCA6390，需替换为 Find X2 Pro 的 board-2.bin/wlan 固件并核对 PCIe/GPIO |
| **声音 / 震动** | 无驱动 | **可用**：ADSP + WCD938x，听筒/主麦已通 VoLTE，扬声器可用 | 同为 SM8250 ADSP + WCD938x，需核对 Find X2 Pro 音频路由与功放（PA） |
| **摄像头 & 闪光灯** | 无驱动（打开即死机） | **完整可用**：后置多摄 + 前置预览、拍照、反差对焦、变焦、闪光灯/手电筒（`/dev/hk-torch`）；人像景深不支持 | **4 颗传感器固件已在本地验证可 100% 解出（见第 5 节）**；供电需从 `pm8008i` 改为 Find X2 Pro 的 `pm8009` + GPIO 固定 LDO |
| **SIM 卡 / 蜂窝** | 无驱动 | **完整可用**：基于 `hackios-op8pro` 的 SDX55 驱动（`tools/nf/cell/`），支持移动数据、双向 SMS、VoLTE 双向通话 | 同为 SM8250 + PCIe 2 SDX55；需核对控制 GPIO、只读 EFS 保护；无 SLPI 距离传感器（贴耳不熄屏） |
| **苹果生态服务** | 无 Secure Enclave | 无 Secure Enclave | iMessage / FaceTime / App Store / Apple ID / iCloud / 推送均不可用（VoLTE 电话、普通 SMS、移动数据不受影响） |

---

## 5. Find X2 Pro 摄像头固件实测解析结果（已验证）

### 本地现成传感器二进制路径
`/Volumes/rain-shen/oppo/ROM-FindX2Pro-CameraFirst/02-materials/dump/odm_camerafix.tree/lib64/camera/`

### `camsensor.py` 适配发现（重要）
- 4 个 `.bin` 均为标准 `QTI Chromatix Header` + `Parameter Parser V2.0.0`（与一加 8 同代）。
- 原版 `instantnoodle-xnu/tools/camsensor.py` 直接跑会报错，原因已精准定位：**OPPO 在 `resolutionData` 结构体开头比一加 8 多插了 1 个 64 位字段**——单个模式元素大小从 `408 B`（51×u64）变为 **`416 B`（52×u64）**，内部字段索引整体 `+1`（`fps` 从偏移 `88` 变为 `96`，`stream` 从 `w[2]` 变为 `w[3]`，`lanes`/`settle`/`cphy`/`writes_sid` 从 `w[12], w[15], w[16], w[20]` 变为 `w[13], w[16], w[17], w[21]`）。
- 按 `416 B` +1 字段偏移实测，**4 颗镜头的模式与寄存器写入表已 100% 干净解出**：

| 镜头 | 文件名 | I2C Slave / Chip ID | 模式数 | 典型模式（分辨率 / PHY / 帧率） | 单模式寄存器写入数 |
|---|---|---|---|---|---|
| 主摄 48MP (IMX689) | `com.qti.sensormodule.semco_imx689.bin` | `0x34` / `0x689` (`id_addr=0x16`) | 18 | `8000×6000` / `4000×3000`, 3-trio C-PHY, 30/60 fps | 103–106 |
| 超广角 48MP (IMX586) | `com.qti.sensormodule.semco_imx586.bin` | `0x20` / `0x586` (`id_addr=0x16`) | 13 | `8000×6000` / `4000×3000`, 3-trio C-PHY, 21/30/60 fps | 94–100 |
| 潜望长焦 13MP (S5K3M5) | `com.qti.sensormodule.semco_s5k3m5.bin` | `0x5a` / `0x30d5` (`id_addr=0x0`) | 13 | `4208×3120` / `2104×1560`, 4-lane D-PHY, 30/60 fps | 54 |
| 前置 32MP (IMX616) | `com.qti.sensormodule.qtech_imx616.bin` | `0x20` / `0x616` (`id_addr=0x16`) | 4 | `6560×4928` / `3280×2464` / `1640×1232`, 4-lane D-PHY, 24/30 fps | 87–89 |

- **供电与闪光灯差异**：
  - 闪光灯位于 `pm8150l@5/qcom,leds@d300`（flash 最高 1500 mA，torch 最高 500 mA），可直接复用 `instantnoodle-xnu` 的 `/dev/hk-torch`。
  - 相机供电不同于一加 8 的 `pm8008i`，Find X2 Pro 走 **`pm8009@a` GPIO + 8 路 GPIO 固定 LDO**（`camera_vana0..4_ldo`、`camera_vaf0_ldo`、`camera_ois_tele_ldo`），需从 `dtbo-full.json` 的 **overlay #23** 精确提取每颗镜头的 CCI 总线、CSIPHY 编号、MCLK/RESET GPIO 与供电引脚。

---

## 6. 关键本地路径与环境依赖

### 核心参考代码与资料
- UniXNU 源码：`/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/01-参考源码/UniXNU/`
- HakiOS SM8250 主参考库（OnePlus 8, iOS 16.5）：`/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/01-参考源码/instantnoodle-xnu/`
  - 摄像头内核/用户态：`xnu/files/bsd/dev/instantnoodle_camera.c`、`hk_camera.c`、`userland/src/camera_{device,isp,gpu}.c`、`tools/camsensor.py`
  - 蜂窝/SIM：`tools/nf/cell/`（`README.md`、`port.py`、`voice_port.py`、`cell_dt.cpp`）
- OnePlus 8 Pro 基带参考库：`/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/01-参考源码/hackios-op8pro/`
- 小米 10S SM8250 文档参考：`/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/01-参考源码/hakios-thyme/`
- Find X2 Pro 设备资料：`/Volumes/rain-shen/oppo/HakiOS-FindX2Pro/02-设备资料/`（`dtbo-full.json`、`固件清单.md` 等）
- Find X2 Pro 摄像头固件 dump：`/Volumes/rain-shen/oppo/ROM-FindX2Pro-CameraFirst/02-materials/dump/odm_camerafix.tree/lib64/camera/`
- Platform Tools：`/Volumes/rain-shen/oppo/platform-tools/fastboot`

### 本机（Mac M1 Pro）工具链缺口
- 当前 Mac **尚未安装** Xcode `iphoneos` SDK、Rust/Cargo、Meson。如需从源码编译用户态 iOS dylib（如 `libhackios-media.dylib`、`NativeAdrenoMetal.bundle` / Mesa Turnip），需先补齐对应工具链，或使用 Docker/Linux 构建容器（如 `instantnoodle-xnu` 文档中的构建容器方案）。

---

## 7. 给 Antigravity 的接手建议（两条可选路线）

### 路线 A（推荐主线）：启动阶段二，基于 `instantnoodle-xnu` 移植 HakiOS（iOS 16.5）
1. **解析 Find X2 Pro 设备树 overlay #23（`oplus,dtsi_no=0x4a7a`）**：写脚本从 `02-设备资料/dtbo-full.json` 提取 Find X2 Pro 专属的面板/DSI、触摸、电源/PM8009、QCA6390、WCD938x、4 颗摄像头（CCI/CSIPHY/GPIO）及 SDX55 控制脚映射表，沉淀为板级配置文档。
2. **搭建 `instantnoodle-xnu` 构建环境并跑通 Find X2 Pro 首次 RAM 启动**：先沿用纯内存启动方式（绝不碰 `sda11` / `boot`），优先点亮显示 + MDP + 触摸 + 用户态 Turnip Metal 硬件加速，彻底解决卡顿问题。
3. **分阶段接入外设**：
   - 先给 `camsensor.py` 打 416B 补丁生成 4 份 `.tab`（优先点亮与一加 8 同型号的超广角 IMX586，再上主摄 IMX689、前置 IMX616、长焦 S5K3M5）；
   - 依次迁移 QCA6390 Wi-Fi/BT、ADSP/WCD938x 音频，最后接入 `tools/nf/cell/` 的 SDX55 基带（数据/SMS/VoLTE）。

### 路线 B（可选验证支线）：先给当前 UniXNU（iPadOS 17.7.11）补用户态 GPU
- 若想先验证 Run 19 的 Adreno 650 内核驱动在 iPadOS 17 上的流畅度提升，可准备 `NativeAdrenoMetal.bundle` + Mesa Turnip `libvulkan_freedreno.dylib` 的 `GpuAddon` 与额外 TrustCache 放进 `sda12` 并开启 `sheng-fb-gpu=1`；但需注意 UniXNU 上 Wi-Fi、音频、摄像头、SIM 卡均无现成驱动，长期实用仍应以路线 A 为主。
