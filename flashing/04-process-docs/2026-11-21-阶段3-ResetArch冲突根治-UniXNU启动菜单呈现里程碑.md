# 阶段 3 终极突破：Reset Arch Protocol 冲突根治，UniXNU 图形启动菜单成功呈现（2026-11-21）

> **一句话总结**：针对用户真机截图（`IMG_4716.jpeg`）最后一行 `ASSERT [ResetSystemRuntimeDxe] ResetSystem.c(182): gEfiResetArchProtocolGuid already installed` 精确定位为**两个驱动重复安装同一协议**，移除冗余的通用版驱动、重编译固件并零写入加载后，**UniXNU 图形启动菜单成功出现**——从 UEFI 固件到 UniXNU 启动管理器的完整链路彻底打通！用户现场确认："出现 UniXNU 启动菜单"。
> **红线核查**：全程零写入（`fastboot boot` 只加载 RAM），未 flash/erase/-w/碰 GPT，`05-刷机/` 保持为空。

---

## 1. 截图根因判读

用户提供的真机启动截图显示 UEFI DXE 阶段已完整加载全部驱动（`SdDxe`、`DDRInfoDxe`、`SimpleFbDxe`、`WatchdogTimer`、`GpioDxe`、`UsbBusDxe`、`BdsDxe` 等），最后停在：

```
ASSERT [ResetSystemRuntimeDxe] ResetSystem.c(182):
  &gEfiResetArchProtocolGuid - already installed in database
```

关键判读：
- **这是 ASSERT（主动断言），不是崩溃（fault/exception）**——说明固件逻辑走到了预期之外的重复安装点，但 CPU/内存全程正常；
- 之前三个历史崩溃点（UFSDxe SmmuConfig、TzDxe TrustZone 重入、ButtonsDxe 空指针）**已全部跨过**；
- 失败点从"硬件层崩溃"推进到"软件配置冲突"，是可精确修复的最后一道坎。

## 2. 根因定位（全树搜索确认双重安装）

`gEfiResetArchProtocolGuid` 在平台配置中被**两个驱动同时安装**：

| 驱动 | 引入位置 | 来源 | 加载时机 |
| :--- | :--- | :--- | :--- |
| `MdeModulePkg/Universal/ResetSystemRuntimeDxe/ResetSystemRuntimeDxe.inf` | `DXE.inc:29` | EDK2 通用源码版 | 截图最后加载（触发 ASSERT） |
| `Binaries/findx2pro/QcomPkg/Drivers/ResetRuntimeDxe/ResetRuntimeDxe.inf` | `APRIORI.inc:59` + `DXE.inc:121` | 高通 SM8250 厂商二进制版 | APRIORI 早期加载，已先安装协议 |

## 3. 修复方案与实施

**决策**：保留厂商版、移除通用版。理由：
1. 厂商版 `ResetRuntimeDxe` 是高通 kona 平台定制，能正确驱动 PMIC/PS_HOLD 硬件复位；
2. 厂商版位于 APRIORI，按设计先加载并已成功安装协议；
3. 通用版不识别 SM8250 电源管理硬件，即便替换也会引入新风险。

**修改**：在 `Platforms/OPPO/findx2proPkg/Include/DXE.inc` 注释掉通用版 INF，并附诊断注记。全树搜索确认无其他引入点。

**重构建结果**：
- 新 `SILICIUM_UEFI.fd`：2,097,152 B，SHA-256 `238d1a5e021be5b0d251ac80c264c84c54fc79359c63a31ef221e4c2d1a727bb`；
- `_FVH` 签名位于偏移 40，结构完整。

## 4. 新引导镜像与零写入验证

用新 FD 重新编译 BootShim（112 B，`FD_BASE=0x9FC00000`/`FD_SIZE=0x200000`）并以真机 header v2 ABI + 522,926 B 独立段 SoC DTB 组装：

| 项 | 值 |
| :--- | :--- |
| 镜像 | `03-产物/2026-11-21-findx2pro-stage3-hv2-diag/findx2pro-boot-hv2-resetfix.img` |
| 尺寸 | 1,499,136 B |
| SHA-256 | `a7a8c6a7bdc12ae7e4018f12883e90b5b34c6635dc28092ead7762e0743eecdd` |
| Header | v2；kernel@0x8000；DTB 独立段@0x1f00000（522,926 B） |
| 内嵌 FD 校验 | 逐字节等于新固件（sha `238d1a5e...`），`_FVH`@40 |

**真机零写入执行**（设备 `23e4fe6c`，电量 100%）：
```text
$ adb reboot bootloader
$ fastboot boot findx2pro-boot-hv2-resetfix.img
Sending 'boot.img' (1504 KB)   OKAY [0.043s]
Booting                        OKAY [0.135s]
Finished. Total time: 0.179s
```
启动后设备状态：连续 60 秒 `fastboot=0 / adb=0`（固件稳定执行，无秒回复位）。
**用户现场确认：屏幕出现 UniXNU 图形启动菜单。**

---

## 5. 里程碑意义与后续

完整启动链现状：
```
XBL(原厂) → ABL(原厂) → BootShim → SILICIUM_UEFI.fd(DXE全就绪)
  → BdsDxe → UniXNU.efi → ★ UniXNU 图形启动菜单 ✅ 已达成
  → DarwinBoot → kernel.macho (已构建)
  → userland (IPSW userdata + trust cache，构建中)
```

| 阶段 | 状态 |
| :--- | :--- |
| 阶段 1 离线构建 | ✅ 完成 |
| 阶段 2 QEMU 仿真 | ✅ 完成 |
| 阶段 3 零写入真机（进 loader） | ✅ **本轮达成：UniXNU 菜单呈现** |
| 阶段 4 冷备份 + 镜像 | ✅ 完成（18 分区 + GPT + dual_sys 工具链） |
| userdata/trust cache 补齐 | 🔄 进行中（IPSW 组件 Range 提取 37.9%） |
| 阶段 5 破坏性刷机 | 🔒 禁止（无 9008 救砖链路 + 门禁要求用户清醒明确确认） |

**注意**：`fastboot boot` 菜单里的启动项若指向尚未落盘的 userdata（userdata-only 方案需先收缩 userdata 分区、刷入 OS 镜像），点击启动会失败——这是预期内的，因为持久化还没做。当前达成的是**引导管理器层**的完整验证。
