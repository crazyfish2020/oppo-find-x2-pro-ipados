# 刷机资料目录（OPPO Find X2 Pro / iPadOS）

这是"把 iPadOS 刷进 `unixnu` 分区直到开机"的完整过程、脚本、分区文件、镜像、结果与注意事项。所有文件来自本机实测记录，非推断。

> 阅读入口：仓库根目录的 `FLASHING-GUIDE.md`（刷机与分区指南）与 `HANDOFF-ANTIGRAVITY-2026-12-19.md`（移植交接报告）。本目录是它们引用的原始文件。

## 目录结构

| 目录 | 内容 |
|---|---|
| `01-scripts/` | 刷机脚本、预检脚本、回退演练脚本、数据种子/打包脚本 |
| `02-partition-gpt/` | dual_sys 切分区的主备 GPT（before/after 四份）、切片配置 `plan.json`/`plan.env`、TWRP 内执行脚本 `twrp.sh`、校验和 |
| `03-boot-image/` | 最新可开机引导镜像 `boot-findx2pro-desktop-gop.img`（12 MiB）、数据种子 `data-seed-3g-...dbr` |
| `04-process-docs/` | 刷机执行方案、门禁计划、阶段 5 决策卡、dual_sys 切分区完成记录、零写入里程碑 |
| `05-results/` | 真机结果、判读报告、B-line 结果、冷备份 SHA-256 清单 |

## 关键文件速查

- **安全刷机脚本**：`01-scripts/03_flash_unixnu_safe.sh` —— 三道门禁（SHA-256 校验 → 检测 unixnu 分区 → 输入 `FLASH_UNIXNU_ONLY` 二次确认），只写 `unixnu`（sda12），绝不碰 `userdata`/`boot`。
- **引导镜像**：`03-boot-image/boot-findx2pro-desktop-gop.img`，SHA-256 `d425c32b33fad1aba4884b699d50531de7b124fcf720b8763334c50fb9a735b3`。
- **分区表**：`02-partition-gpt/gpt-{primary,backup}.{before,after}` —— 切分前后四份，撤销时把 `*.before` 按原顺序写回（backup LBA 60715003 共 5 块、primary LBA 0 共 6 块，块大小 4096）。
- **切分脚本**：`01-scripts/split.sh`（TWRP 内）+ `run-split.sh`（Mac 端）。

## 核心命令

```bash
# 1) 写 iPadOS 根卷到 unixnu（唯一可写目标）
fastboot -s 23e4fe6c flash unixnu userdata-root.img

# 2) RAM-only 临时引导（不改写 boot 分区）
fastboot -s 23e4fe6c boot flashing/03-boot-image/boot-findx2pro-desktop-gop.img
```

## 注意事项（务必阅读）

1. `userdata`（sda11，189.62 GiB）是 Android 主系统和个人数据，**只读勿动**；HakiOS/iPadOS 根卷只能写 `unixnu`（sda12，32 GiB）。
2. 严禁对 `userdata`/`boot`/`recovery`/`dtbo`/`vbmeta` 执行 `flash`/`erase`/`format`。
3. 所有镜像验证用纯内存 `fastboot boot`，显式指定序列号 `23e4fe6c`。
4. 无 9008 救砖链路（厂商签名 firehose 闭源），最坏情况无法软件救回；因从不碰 boot/recovery，设备始终可进 fastboot/TWRP。
5. `flash-userdata-retry.sh` 开头已加 `BLOCKED` 并直接 `exit 1`——切分后 userdata 属于 Android，不要再往那里刷。
6. 回退 Android：先写回原始 GPT，再 TWRP 格式化 Data，最后 `flash-a17.sh` 恢复 boot/system/system_ext；userdata 数据不可恢复。
