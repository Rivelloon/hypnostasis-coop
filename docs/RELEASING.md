# 版本发布与回退

玩家固定入口：[最新安装 ZIP](https://github.com/Rivelloon/hypnostasis-coop/releases/latest/download/Hypnostasis-Coop-Steam-Windows.zip)。当前稳定版 **coop-v1.0.10**，适配原游戏 **27107930**。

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

## 合作者制作后续版本

以下步骤适用于所有后续版本，不绑定某个补丁号。玩家已安装 1.0.7 时，正常的协议 1 更新不再要求他们重新下载 ZIP；维护者仍需发布完整 ZIP 和兼容元数据，启动器才能自动获取。只推 main、只改版本文字、只上传 ZIP 都不算完成发布。

### 先区分 Mod 改动与原游戏更新

仅 Mod 改动：更新 `installer/windows/steam/SteamInstaller.cs` 的 `ReleaseVersion`，完成代码改动与对应回归，更新 README、安装说明和本次版本验收记录。保持原游戏指纹和资源索引不变，不能为了绕过校验改掉它们。

原游戏也更新：先审查新 EXE 中的脚本、场景及资源差异并完成适配。同步核对 `metadata/game-version.json`、新的 `metadata/game-index-<build>.json`、`installer/windows/tools/LocalBuilder.cs` 的构建指纹与版本、`Build-SourceBundle.ps1` 的索引 SHA/包版本、`Build-SteamBundle.ps1` 的默认索引、`SteamInstaller.cs` 的引擎指纹和旧安装恢复规则，以及 `tools/build_local.py` 等开发入口。用 `rg` 搜旧 build/hash 查漏，但保留明确用于旧版迁移和历史验收的值，不能全仓替换。

`SteamBridge.cs` 是已安装在玩家电脑上的固定入口，正常更新不会换掉它。兼容协议必须继续支持旧入口的参数转发；下载到的新 `SteamLauncher.exe` 承担 `--bridge-prepare <root> <game> <report>`，不能依赖玩家旧执行器识别新游戏。`worker.json`/`active.json` 及协议 1 的结构要保持兼容；变更这些合约前另做迁移方案。

### 构建并生成两个附件

在仓库根目录、Windows PowerShell 5.1 中运行，构建目录必须是本轮新目录。下面从生成的 package.json 取版本与指纹，不手写第二套容易不一致的值：

```powershell
$bundleDir = '.local/release-candidate/bundle'
$releaseDir = '.local/release-candidate/assets'
powershell.exe -NoProfile -ExecutionPolicy Bypass -File installer/windows/steam/Build-SteamBundle.ps1 -Destination $bundleDir
if ($LASTEXITCODE -ne 0) { throw 'Build failed' }
$package = Get-Content (Join-Path $bundleDir 'package.json') -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Path $releaseDir -Force | Out-Null
$compatibility = [ordered]@{
    release_tag = $package.release_tag
    game_build = $package.game_build
    original_sha256 = $package.original_sha256
    bridge_protocol = 1
}
$metadataPath = [IO.Path]::GetFullPath((Join-Path $releaseDir 'compatibility.json'))
[IO.File]::WriteAllText($metadataPath, ($compatibility | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
$zipPath = Join-Path $releaseDir 'Hypnostasis-Coop-Steam-Windows.zip'
if (Test-Path $zipPath) { throw 'Use a new candidate directory; do not overwrite a validated archive' }
Compress-Archive -Path (Join-Path $bundleDir '*') -DestinationPath $zipPath -CompressionLevel Optimal
Get-FileHash -Algorithm SHA256 -LiteralPath $zipPath,$metadataPath
```

ZIP 内直接是 package.json、一键入口、patch 和 tools，不多套一层目录。成包后验证清单、产品源与候选提交一致；测试和发布必须使用这份冻结包。测试中改了产品或工具，重新构建并补受影响检查，不能沿用旧测试哈希。

### 必须留下的验证与发布记录

1. 使用真正的已发布旧包建立隔离安装，验证新包迁移与卸载；模拟 Steam 更新原 EXE 后验证匹配选择。原档副本与玩家实际存档严格分开。
2. 用新包的构建器验证安装结果；更新路径额外从**已发布旧版本的执行器**出发，下载/调用新执行器并提交新状态。只用新执行器测自己不证明旧用户可更新。覆盖断网、下载损坏、无兼容包、准备失败，以及仍兼容时继续旧版。
3. `test_steam_bridge.ps1` 读取目标包版本，接受真实旧版 `-OldBundle`，完成安装、幂等和启动后记录 `install-phase.json`。待该 PowerShell 退出后，在新进程运行 `test_steam_bridge_finish.ps1 -Bundle <同包> -Game <原游戏> -Workspace <同一隔离目录>`，验证原 EXE 替换、未知游戏拒绝及卸载，最终生成 `result.json`。拆成两个进程，避免测试宿主的 Windows 模块检查句柄影响 EXE 替换。
4. 后续版本用 `test_steam_bridge_upgrade.ps1`，参数包括真实已发布的 `-PreviousBundle`、拥有旧 active/worker/运行缓存的 `-ExistingIsolatedHome`、隔离 `-Game`、目标 `-Zip`、直接安装的 `-InstalledState` 和新 `-Evidence`。它在旧执行器上测试失败保留、实际新执行器构建、结果一致、回退指针及不降级。必须先核对旧包与公开附件 SHA；不要用新版二进制改版本号冒充旧版。`SteamBridgeUpdateTests.cs` 另保留 1.0.7 的旧游戏模拟夹具，其覆盖范围不同。
5. 发布后再用旧版执行器走真正公开的 `SteamBridgeWorker.Update`，验证目录、兼容信息、ZIP 的匿名下载；如果复用已验目标缓存，明确记录。固定入口启动、Steam UI 点击与跨电脑联机分开描述。
4. 游戏发生变化或玩法改动涉及存读时，补对应原引擎加载、旧档副本冷读与受影响多人机制回归。Steam 按钮启动、大厅版本和账号初始化要核验；跨机邀请/Overlay 未实际验证时如实标注。
5. 推送候选提交后，在 GitHub Releases 创建草稿：新 tag 固定到已验提交、非 prerelease，上传上述两个附件；核对 digest/大小，再发布为 Latest。保留历史 Release。发布说明写明支持的原游戏 build、存档兼容范围、变化与已知边界。
6. 匿名下载两个附件并核对本地 SHA，再让旧执行器从真实公开地址执行一次更新；把结果写入新的 `metadata/release-coop-v<版本>.json` 和对应验收文档。发布记录可后续另提交，已发布标签与附件不改。

参考当前 `metadata/release-coop-v1.0.7.json` 的两个 assets、固定提交、公开下载与更新结果结构。`.local/` 下的个人发布脚本和凭据不属于协作依赖；合作者可以用自己的 GitHub 发布权限完成同样步骤，不能要求复制本机 `.local` 或令牌。

## 失败与回退

下载和构建先完成并校验，再原子提交 active/worker 指针，保留 previous。游戏运行时不更新；原文件构建前后重复校验。未知游戏或无对应包时停止并解释；离线仅可运行仍匹配实际游戏的已验证缓存。不能让原游戏升级后回退加载旧游戏的 Mod 包。

缓存清理只处理所有权、文件清单和哈希均正确的旧目录；用户额外文件保留。安装器保留原 Steam 启动选项，卸载恢复仍属于我们的选项，不覆盖用户后改值。存档不由启动器读取或改写。

撤回玩法改动需发布更高版本号修复版，不将 Latest 指向低版并期待降级。旧版读新版存档需要另评估；不能将新修复过的档降级到仍含旧缺陷的版本；1.0.8 保留整体存档结构并增加可选压力修订标记。

本轮证据：[Steam 入口验收](game/Steam持久启动入口验收-2026-11-29.md)、`metadata/steam-bridge-27020976.json`、`metadata/release-coop-v1.0.7.json`。1.0.5 的 Boss 修复与游戏适配、1.0.6 的以太仓库存档保护仍保留，不以本次启动器测试代替历史玩法验收。

## 原游戏更新时的发行一致性

更新原 EXE / 引擎 / 索引指纹后，运行 `python tools/check_repo.py --allow-product-changes`；当前检查会同时核对握手 `ModVersion`、`Util` 正式档识别、Python/C# 构建器、资源数量与安装器，不可只更新 `metadata/game-version.json`。旧原版识别条目继续保留用于迁移。

跨原游戏版本回归用真实上一版 worker 和 active 记录，配合新版原 EXE；`tests/tools/SteamBridgeUpgradeTests.cs` 在游戏指纹改变时要求断网、无适配或坏包明确拒绝旧缓存，在同原游戏版本时才允许离线继续旧版。新 helper 成功后必须生成与一键安装相同的 PCK；失败时 active/worker 指针不得改变。最终公开发行后另用真实公开目录、兼容附件与 ZIP 验证一次，不能只写受控下载测试通过。

原作未开启的实验机制保持其开关，先满足静态依赖和旧存档兼容，不用为它们另行扩展多人玩法。当前 27079425 的盐自动存档和硫磺商店均关闭。
