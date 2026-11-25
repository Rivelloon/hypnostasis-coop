# G 可选日志覆盖

这 5 项源只增加原生崩溃定位日志，不改变产品入口、资格或恢复规则，不是待批准产品修复的提前合入。默认构建不加载本目录。

`manifest.json` 的 4 个 `production` 条目必须与当前生产 SHA 精确对应。`scripts/filesystem/fs.gd` 不在原 143 项 patch 中，标记为 `original-game-derived`：记录原游戏完整 exe SHA、原 FS GDC MD5、解编译祖先 SHA 和实际日志源 SHA。组合该覆盖时必须提供自己的原 `--game`，整个 exe SHA 必须一致。没有附带原版反编译目录、游戏资源、存档或密钥。

显式启用方法见 [TESTING.md](../../TESTING.md)。某些诊断只在 `--batch-native-diagnostics` 下输出。构建启用与运行参数必须同时满足。原 FS 等文件来自本地原游戏的日志适配，仓库公开授权范围由项目所有者统一决定；本目录不代表原游戏资源的再分发许可。

即使全部哈希和脚本与 G 一致，新构建也应记录自己的 PCK、引擎及输入 SHA。不要复用旧结果的“PASS”；引擎头、native DLL、profile 或 project 合成顺序不同都会影响是否能叫字节重放。
