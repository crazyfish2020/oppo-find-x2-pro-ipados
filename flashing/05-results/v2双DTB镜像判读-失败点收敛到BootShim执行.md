# v2 双 DTB 镜像判读：失败点收敛到 BootShim 执行（2026-11-21 11:46）

> **结论**：构造「v2 header + kernel 内 appended firmware DTB（BootShim 用）+ 独立段 SoC DTB（ABL 用）」的双 DTB 镜像，真机 `Booting OKAY` 但设备最终回 ColorOS 正常系统，UniXNU 未启动。结合前一版 v2 单 DTB（进 TWRP recovery），**两版都 `Booting OKAY`、都没进 UniXNU** → header v2 ABI 已正确，DTB 布局已排除，**失败点确定收敛到 kernel 段 BootShim+FD 的执行**。全程零写入。

## 1. 双 DTB 镜像构造

动机：v2 单 DTB 镜像把 3.7KB firmware DTB 挪走后，BootShim 可能找不到自己的 DTB。双 DTB 版让两者并存：

| 项 | 值 |
| :--- | :--- |
| 产物 | `03-产物/2026-11-21-findx2pro-stage3-hv2-dualdtb/findx2pro-boot-hv2-dualdtb.img` |
| 尺寸 / sha256 | 1,687,552 B / `78c0421f3ed77e577bef5737307ed625bddef4ff2a98c0978ee299cca2393520` |
| header | v2，dtb_size=522926，dtb_addr=0x1f00000 |
| kernel 段 | gzip(shim 112B + FD 2MiB) + **appended firmware DTB 3,703B** @0x11a2e3 |
| 独立段 | **SoC DTB 522,926B** @0x11c000（A17 真机 DTB） |
| 验证 | 两处 fdt magic 正确；kernel 解压后 `unused_data=3703B`、`@0x38=ARM\x64` |

## 2. 真机判读

背靠背第 1 次即传通：
```
Sending 'boot.img' (1648 KB)  OKAY [0.042s]
Booting                       OKAY [0.152s]
```
之后 20 秒 adb/fastboot 全无，约 35 秒后恢复为 adb device：

| 检查 | 结果 |
| :--- | :--- |
| `uname -a` | `Linux ... 4.19.157-color597-os15pro-perf ... Toybox`（ColorOS 15 内核）|
| `ro.boot.mode` | `normal` |
| `ro.build.display.id` | `KB2000_16.0.5.701(CN01)` |
| uptime | 刚启动（0 min）|

**不是 UniXNU。设备 ABL 加载镜像后回退到 ColorOS 正常启动。**

## 3. 两版 v2 对照——失败点收敛

| 镜像 | kernel 内 fw DTB | 独立段 SoC DTB | ABL 加载 | 最终系统 |
| :--- | :--- | :--- | :--- | :--- |
| v2 单 DTB (`cfe01aa0…`) | ❌ 无 | ✅ 522926B | `Booting OKAY` | TWRP recovery |
| v2 双 DTB (`78c0421f…`) | ✅ 3703B | ✅ 522926B | `Booting OKAY` | ColorOS 15 normal |

两版共同点：**ABL 都 `Booting OKAY`（header v2 ABI 正确、DTB 布局不再是拦路虎），但 UniXNU BootShim 都没能执行并进入 loader**。

由此确定：
- header v0→v2 的更正是对的（消除 Load Error / 3 秒秒回）；
- DTB 位置/内容不是当前阻断；
- **失败点在 kernel 段的 BootShim+FD 执行链路**——即 ABL 把 kernel 段搬到内存后，BootShim 的第一条指令是否被执行、是否成功把 FD 搬到 0x9FC00000 并跳转，UEFI FD 是否正常初始化。

## 4. BootShim 执行链分析（`BootShim.S` 59 行全文）

```
_Head:
  adr x1, _Payload        ; 当前实际加载地址
  b _Start
_Start:
  ldr x5, =FD_BASE        ; 0x9FC00000
  cmp x4, x5              ; x4=当前地址 == FD_BASE?
  beq _Entry              ; 是→直接跳
  ldr x6, =FD_SIZE        ; 0x200000
_CopyLoop:
  ldp x2,x3,[x4],#16
  stp x2,x3,[x5],#16      ; 搬 FD_SIZE 到 0x9FC00000
  subs x6,x6,#16
  b.ne _CopyLoop
_Entry: br x5             ; 跳到 0x9FC00000
```

ARM64 header：text_offset=FD_BASE=0x9FC00000，image_size=0x200070（shim+FD），magic `ARM\x64` 均在正确偏移。

**待验证的 L3**：
- ABL 是否真的把 kernel 段搬到 text_offset(0x9FC00000) 还是搬到 0x80000（标准）？真机 Linux kernel 的 text_offset=0x80000，我们的是 0x9FC00000——ABL 对非标准 text_offset 的处理未知。
- 若 ABL 搬到 0x80000，BootShim 的 `_CopyLoop` 会把 FD 从 0x80000 搬到 0x9FC00000 再跳，理论上可行；但若 0x9FC00000 被 ABL 占用/保留（`kboot_uboot_logmem` 窗口），搬移会失败。
- UEFI FD 本身能否在这台机器上跑（阶段 2 QEMU 全绿只证明通用 x86 QEMU 环境，非本机真机）。

## 4.5 用户一手观察（11:49）——推翻"BootShim 没执行"的判断

用户现场观察：**"刚看到刷了一下，拍了很多代码，重启了就"**——即屏幕上有**大量代码输出**之后才重启。这是关键的一手证据：

- 此前基于"设备回 ColorOS/uname 是 Linux 4.19"推断"BootShim 没执行"，**这个判断是错的**。
- 实际情况：**BootShim/UEFI 执行了，并把调试输出刷到屏幕（framebuffer），之后崩溃或看门狗复位，重启回 ColorOS**。
- 佐证：设备 uptime 反复归零（每次测试后都是 `up 0 min`）、`crashrecovery.rescue_boot_count=1`。
- 意义：失败点从"BootShim 根本没跑"推进到"BootShim 跑了、有输出、但中途崩溃"。这是**质变**——说明 FD 已被执行，问题在 FD 内部的某个驱动/初始化阶段。

**日志抓取现状**：屏幕代码是 framebuffer 输出（earlycon 走 UART 但本机无 USB 转串口，只有蓝牙串口），pstore 只有 Android 账号日志、logfs 无内容、`/dev/mem` 不存在。因此**用户拍的屏幕照片是当前唯一能读到那些代码的一手证据**，已请求提供。

补充测试：**text_offset=0x80000 补丁镜像**（`d6435e41…`，把解压后 payload 的 text_offset 从 0x9fc00000 改为标准 0x80000，重 gzip 重组，验证全过）真机同样 `Booting OKAY` → 回 ColorOS normal，未解决。说明 text_offset 也不是关键变量。

## 5. 下一步（按价值排序）

1. **★读屏幕代码照片（最高优先）**：用户已看到 BootShim/UEFI 刷出大量代码后重启。照片里的内容能直接定位崩溃在执行链哪一步（BootShim 搬移 / UEFI FD 初始化 / 某个 DXE / SimpleFbDxe / payload）。这是从"跑了但崩"到"具体哪行崩"的唯一捷径。
2. **抓 UEFI 早期输出**：屏幕走 framebuffer，本机无 USB 转串口。若需持续抓日志，考虑①手机端录屏（用户侧）、②串口线（需硬件）、③改造镜像让 FD 把日志写到一个可读取的分区/内存区。
3. text_offset=0x80000 已实测无效（同样回 ColorOS），从候选排除。
4. 对比 A17/A16 真机 boot.img 的 kernel 段加载地址与 cmdline，确认是否有我们必须复刻的字段（但既然 BootShim 有输出，FD 执行已启动，此项优先级下降）。

## 6. 红线

全程零写入：`fastboot boot` 只加载 RAM；boot 分区未变（原厂 ANDROID! + 60MB kernel）；05-刷机 空。阶段 4/5 未动。

原始日志：`04-验证/阶段3-零写入测试/2026-11-21/manual-retry-hv2-dualdtb.log`。
