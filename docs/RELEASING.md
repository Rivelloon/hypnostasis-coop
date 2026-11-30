# 版本发布与回退

玩家固定入口：[最新安装 ZIP](https://github.com/Rivelloon/hypnostasis-coop/releases/latest/download/Hypnostasis-Coop-Steam-Windows.zip)。当前稳定版 **coop-v1.0.7**，适配原游戏 **27020976**。

## 版本与更新协议

- Mod 标签为 `coop-vX.Y.Z`；`SteamInstaller.cs` 的 ReleaseVersion 与 package.json、兼容元数据必须一致。新版本递增，不覆盖已发布标签或附件。
- 1.0.7 持久入口查询公开 `releases?per_page=100`，过滤草稿和预发布，选择与本机原 EXE SHA 和 Steam build 匹配的最高版本，而不是盲装全局 Latest。只保留历史版不等于任意旧游戏永久支持；目录扫描当前最多 100 个 Release。
- 每个新正式 Release 必须有两个附件：`Hypnostasis-Coop-Steam-Windows.zip` 和 `compatibility.json`。元数据包括 `release_tag`、`game_build`、`original_sha256`、`bridge_protocol`（当前 1）。两者使用 GitHub 提供的 SHA-256 digest 和大小验证；元数据上限 16 KB。
- 固定 SteamBridge 通过 worker.json 选择并校验版本化执行器。后续兼容版本须保留协议 1 的 `--bridge-run`、`--bridge-prepare` 和 `--bridge-uninstall` 合约；新游戏必须由下载的新执行器及其资源索引构建，不能让旧执行器硬编码旧游戏索引。若必须更改引导协议，另设计显式迁移，不能假称旧入口自动支持。
- 首次从 1.0.6 或更早进入此架构需要一键安装一次。之后每次 Steam 正常启动自动检查。公开仓库不含令牌，玩家无需 GitHub 账号。
- 至少保留最近三个稳定版本及必要游戏 build 的适配版，本轮不删除任何旧 Release。main 日常开发不会触发更新。

## 发布步骤

1. fetch 并核对合作者提交，整合后构建；递增版本并更新说明。用同一冻结包完成相关验收，不能拿未验构建替换发布包。
2. 隔离验证 VDF 保存/恢复、旧安装迁移、原 EXE 外置加载、安装幂等、未知文件拒绝、兼容选择和新执行器构建；原游戏变更时还需资源/脚本及受影响玩法和存读回归。Steam UI 和跨电脑验收分别记录。
3. ZIP 清单逐项校验，无游戏资产、存档、账号和测试资料。生成独立 compatibility.json，记录两附件大小与 SHA；验收来源、失败历史及未覆盖项写清楚。
4. 推送已验源码到 main，以精确提交创建新标签/草稿 Release，上传两个附件，核对服务器 digest 后发布并设 Latest。
5. 匿名查询、下载两附件，复核 SHA。用真正公开更新传输再验证安装选择，记录来源与夹具边界；发布后记录另行提交，不改已发布标签。
6. 清理重复完整测试包，保留一份当前运行包、必要固定参考、测试输入与证据。不为每个用例重复制完整游戏。

## 失败与回退

下载和构建先完成并校验，再原子提交 active/worker 指针，保留 previous。游戏运行时不更新；原文件构建前后重复校验。未知游戏或无对应包时停止并解释；离线仅可运行仍匹配实际游戏的已验证缓存。不能让原游戏升级后回退加载旧游戏的 Mod 包。

缓存清理只处理所有权、文件清单和哈希均正确的旧目录；用户额外文件保留。安装器保留原 Steam 启动选项，卸载恢复仍属于我们的选项，不覆盖用户后改值。存档不由启动器读取或改写。

撤回玩法改动需发布更高版本号修复版，不将 Latest 指向低版并期待降级。旧版读新版存档需要另评估；本版没有存档格式迁移。

本轮证据：[Steam 入口验收](game/Steam持久启动入口验收-2026-11-29.md)、`metadata/steam-bridge-27020976.json`、`metadata/release-coop-v1.0.7.json`。1.0.5 的 Boss 修复与游戏适配、1.0.6 的以太仓库存档保护仍保留，不以本次启动器测试代替历史玩法验收。
