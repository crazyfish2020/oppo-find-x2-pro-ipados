# oppo-find-x2-pro-ipados

OPPO Find X2 Pro (PDEM30 / SM8250 / kona) iOS/iPadOS 移植资料库。

## 文档

- `HANDOFF-ANTIGRAVITY-2026-12-19.md` —— 移植交接报告（给 Antigravity）
- `FLASHING-GUIDE.md` —— 刷机与分区指南
- `flashing/README.md` —— 刷机资料目录索引（**过程 / 脚本 / 分区 / 镜像 / 结果 / 注意事项**）

## 刷机资料目录

`flashing/` 收录了"把 iPadOS 刷进 unixnu 分区直到开机"的完整文件：
- `01-scripts/` 刷机与预检脚本
- `02-partition-gpt/` 主备 GPT（切分前后四份）+ 切片配置
- `03-boot-image/` 可开机引导镜像 + 数据种子
- `04-process-docs/` 执行方案 / 门禁计划 / 里程碑
- `05-results/` 真机结果与判读报告

## 安全红线

- `userdata`（sda11）是 Android 主系统，**只读勿动**；iPadOS 只写 `unixnu`（sda12）。
- 镜像验证只用纯内存 `fastboot boot`，序列号 `23e4fe6c`。
- 无 9008 救砖链路；不碰 boot/recovery。
