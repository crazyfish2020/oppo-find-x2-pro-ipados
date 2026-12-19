# v2 镜像真机判读：`Booting OKAY` 但进 recovery，非 UniXNU loader（2026-11-21 11:35）

> **结论**：header v2 镜像（`cfe01aa0…`）在真机传输成功、**ABL 报 `Booting OKAY`**（不再 `Load Error`、不再 3 秒秒回 fastboot），但设备最终启动进 **TWRP recovery（Android 4.19.157 内核）**，UniXNU UEFI 没起来。header v2 更正让 ABL 接受了镜像（比 v0 进步），但 kernel 段（BootShim+FD）执行后未能进入 loader。守护脚本的"进 loader"判据是**误报**，已纠正。全程零写入。

## 1. 传输与加载（决定性突破）

守护 v4 在 11:35:16 抓到 USB 稳定窗口，背靠背重试第 4 次传通：

```
Sending 'boot.img' (1644 KB)   OKAY [0.045s]
Booting                        OKAY [0.094s]
Finished. Total time: 0.144s
```

- **这次是真正的传输成功 + ABL 接受**（`Booting OKAY`），不是 `Load Error`，也不是 e00002ed 掉线。
- 对比：v0 方案 A/B 全 `Load Error`；v0 基线 `Booting OKAY` 后 3 秒回 fastboot。v2 镜像走出了不同路径。

## 2. 设备最终状态：TWRP recovery（非 loader）

守护在 boot 后 15 秒看到 fastboot/adb 消失，判为"疑似进 loader"（`★ 成功候选`），但后续 adb 恢复后实测证伪：

| 检查 | 结果 |
| :--- | :--- |
| `adb get-state` | `recovery` |
| `uname -a` | `Linux localhost 4.19.157-perf+ ... aarch64`（Android 内核！）|
| cmdline | `oplus_ftm_mode=ftmrecovery`、`androidboot.mode=recovery`、`dtbo_idx=26` |
| logcat | `ro.twrp.boot` → **TWRP recovery** |
| uptime | 9 分钟（系统已完整启动） |

**这是 Android recovery 系统，不是 UniXNU loader。** 守护的"fastboot/adb 消失 = 进 loader"判据太粗糙——设备实际是重启进了 recovery。

## 3. 为什么会进 recovery（推论）

- `misc` 分区全零（无强制 recovery 命令），排除"被写入 recovery 标志"。
- `oplus_ftm_mode=ftmrecovery` 是设备当前配置（用户设置的 rec mode），是默认启动目标。
- 最可能路径：ABL 加载 v2 镜像到 RAM 并 `Booting OKAY` → kernel 段里的 BootShim+FD 执行失败/未输出 → 设备 watchdog 或 ABL fallback → 按 `ftmrecovery` 默认配置进 TWRP recovery。
- 换言之：**ABL 层已通（v2 ABI 正确），失败点后移到 UEFI FD 执行**。

## 4. 本轮排除与确认

| 项 | 结果 |
| :--- | :--- |
| header v2 ABI 是否正确 | ✅ ABL 接受（`Booting OKAY`），比 v0 的秒回/Load Error 都好 |
| UniXNU UEFI 是否起来 | ❌ 没有，设备进了 Android recovery |
| ABL 日志能否抓 | ❌ 本机 logfs 是 FAT12 但无日志（strings 只有 BOOTMGR/Disk error），`/dev/mem` 不存在，无法读保留内存区 |
| 红线 | ✅ boot 分区仍是原厂（ANDROID! + 0x39a6810=60MB kernel），我们镜像 1.68MB 未写入；05-刷机 空 |

## 5. 下一步方向

1. **kernel 段内容**：v2 ABI 对了但 UEFI 没跑起来，重点查 BootShim 执行路径——
   - BootShim 是否需要 v2 镜像里不同的加载地址/DTB 传递方式；
   - 我们 kernel 段是 `gzip(112B BootShim + 2MiB UEFI FD)`，解压后 BootShim 从 ARM64 header 指定地址执行，需确认该地址与 v2 加载约定兼容。
2. **复用真机 ROM 的 boot.img 结构**：A17/A16 开源发布的 boot_permissive.img 是真机验证过的 v2 镜像，可对比其 kernel 段加载地址、cmdline、DTB 传递，找出我们缺的部分。
3. **日志手段**：既然设备能进 TWRP recovery（root），考虑从 ramdump 节点或串口抓 UEFI 早期输出。
4. 守护脚本判据需修正："进 loader"不能只看 fastboot/adb 消失，要加"重新出现后是否 Android recovery"的排除。

## 6. 红线与产物

全程零写入：`fastboot boot` 只加载 RAM，未 flash/erase/-w/写 GPT。手机 boot 分区未变。`05-刷机/` 空。阶段 4/5 未动。

原始日志：`04-验证/阶段3-零写入测试/2026-11-21/auto-cycle.log`（11:35 段）。
