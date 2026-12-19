# B-line nocheck 镜像真机结果（2026-11-25 23:54）

镜像：`03-产物/2026-11-25-b-line/boot-v2-b-line-nocheck.img`
sha256 `017f6174bc5a9d0ea613ab1816281b921893c220f13bc38673e8abd70191c23f`
与 WorkBuddy 的 `boot-v2-b-line-kernel-payload.img` 只差一条指令：解压后内核 0x4c 处的 `b.ne _Dead` 改成了 `nop`。
加载方式：`fastboot boot`，只加载到内存。

## 现象（用户照片）
1. UniXNU 菜单：`config: \EFI\UniXNU\unixnu.toml`，`DBG fs=1 cfg=1 x0=0xAFDFE000`。
   启动项 1 是 "UniXNU - OPPO Find X2 Pro"（xnu），3 秒倒计时后自动启动。
2. DarwinBoot 显示 `Exiting boot services`，顶部出现绿条。绿条表示 loader 已完成交接，正要跳进内核。
   同屏还有 `SecurityLock::LockType: SOFTWARE_LOCK ... LockCapsuleInterface`，这是 ExitBootServices 期间厂商驱动打的日志。

## 结论
- **11-23 到 11-25 的 `fs=0 cfg=0` 问题解决了**：B-line 交接（BootShim 拷到 0xA1000000 + BPAYLOD1 标记）在真机上可用。
- 加载地址检查是"卡在 fastboot 不动"的原因；去掉检查后，BootShim 照常拷贝并跳转。
- 这一轮担心的"payload 被 RamManagerDxe 释放的内存覆盖"问题，在读配置这一步没有发生。
- 完整的链路现在走到了：XBL → ABL → BootShim → UEFI → UniXNU 菜单（读到配置）→ DarwinBoot → ExitBootServices → 跳进内核。

## 源码同步
`Mu-Silicium/BootShim/BootShim.S` 的 `b.ne _Dead` 已改成 `nop`，重新打包能得到和测试镜像一样的 shim。

## 待确认
- 绿条之后屏幕的变化（内核有没有输出、多久重启、重启到哪）。
- 内核根卷仍按名字找 `userdata`，那现在是 Android 的 F2FS。测试后要确认 Android 还能正常开机。
