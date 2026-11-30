# 构建、安装和回退

## 安装和自动更新（coop-v1.0.2 起）

**最新稳定安装包：[一键下载](https://github.com/Rivelloon/hypnostasis-coop/releases/latest/download/Hypnostasis-Coop-Steam-Windows.zip)**；[发布记录与历史版本](https://github.com/Rivelloon/hypnostasis-coop/releases)。当前正式版本 **coop-v1.0.6**，适配 Steam build **27020976**。`main` 是开发源码；自动更新只获取标为 Latest 的正式 Release，不跟随每次源码提交，也不安装预发布包。

**本次 Steam 27020976 补丁若已覆盖游戏 EXE，需要所有人安装一次最新版。旧入口已被原版覆盖时，直接点 Steam 不会运行 Mod 更新器。装好后仍可从 Steam 启动并自动获取后续同游戏版本的 Mod 更新。**

**已安装 1.0.5 且游戏仍为 27020976，可直接从 Steam 启动自动升级到 1.0.6，无需再次手动安装。** 1.0.6 修复仓库拖动物品期间的整队漏存保护，不改变个人仓库归属、时停禁用政策或存档格式。

首次完整解压 ZIP，退出游戏并运行“一键安装.cmd”。此前安装的 1.0.0／1.0.1 需要升级这一次，才能获得游戏内更新入口。以后**直接在 Steam 库点“开始游戏”就会自动检查 Mod 更新**，不需要另开启动器、GitHub 账号、Git 或 Python；可以删除解压目录，保留一份卸载工具更方便。全队升级到同一版本再入房。

1.0.4 起可在联机大厅标题核对本机模组版本。下次启动遇到新版时，下载阶段显示百分比，安装和 Steam 重启期间由独立窗口显示状态。

有新版时，在主菜单开放前下载并核对 GitHub 提供的大小和 SHA-256，核对游戏 build，游戏自行退出后安装器才替换完整 PCK，完成后请求 Steam 重新启动。不会在正在游玩的会话中更新。不兼容当前游戏 build 时不强装；断网、GitHub 限流或跳过检查时，继续已安装版。游戏目录可写时无需提权；受保护目录可能仍出现 Windows 管理员确认，取消后保留现有有效安装。不会修改防火墙或关闭系统安全提示。

“启动游戏（Steam）.cmd”和“一键安装.cmd”仍保留检查更新功能。直接 Steam 启动已包含检查。旧 `--main-pack` / `--path` 自定义启动参数需清空，否则可能绕开安装入口。

Steam 更新**原游戏**或“验证文件完整性”可能恢复原 EXE，使 Mod 入口被覆盖；这种情况需要完成 Steam 更新后重跑适配该 build 的安装器，不能承诺任何未来原版补丁都自动兼容。更新出现问题时保留 `.hypnostasis-coop-steam.json` 和 `hypnostasis.exe.coop-original`，不要手动混拼文件。重复运行安装器会检查和恢复已知的中断状态；更新失败且安装不完整时不会强行重启。

存档位置仍为 `%APPDATA%\HypnostasisCoop`。这次更新不改变存档格式、角色身份、奖励账本或经济规则，安装/卸载不读取、不改写、不删除玩家存档；由原房主、原 Steam 账号读取原来的整队槽位继续。不会自动补发旧档中历史漏发的物品。

仓库公开供阅读和下载。只有维护者 Rivelloon（管理员）和 yuzkkk（写入）能直接推送；其他人可以报告问题或在自己的 fork 提出改动，不能直接改本仓库。发布流程、保留和回退规则见 [版本管理](RELEASING.md)。

## 玩家用：Steam 直启一键安装包（2026-11-29）

现在提供 `installer/windows/steam/Build-SteamBundle.ps1` 制作的 ZIP。玩家完整解压后运行“一键安装.cmd”，安装器自动找 Steam，校验 build 27020976，从本机正版资源构建联机 PCK；保留原 EXE 备份，用同一个原引擎的无内嵌包版本替换 Steam 原启动文件，放置同目录 `hypnostasis.pck`。此后直接从 Steam 正常启动，无需自定义启动参数。旧的 `--main-pack` / `--path` 启动参数需由使用者清除。

安装器需要 Windows 自带 .NET Framework 和管理员权限，不需要 Python。原 DLL 不改，Steam 账号配置不改。压缩包只含 Mod 源、审计索引、自己编译的安装工具、中文说明和[多人差异文档](game/多人模式与单人模式完整差异.md)，不附原游戏资源、测试驱动、存档、身份或日志。安装需约 6 GB 临时空间，完成后净增约 1.7 GB；临时完整构建自动清理。

卸载使用“一键卸载恢复单人.cmd”，校验安装记录、原备份和现有文件后恢复 EXE，删除自己安装的 PCK，保留所有存档。重复安装同一包可识别已安装；同一受支持游戏 build 换 Mod 包时，直接运行新包的“一键安装.cmd”。安装器用已校验的原版备份构建，完成后替换联机 PCK。安装中断后可运行安装或卸载恢复；若文件被其他软件修改或游戏升级到未知版本，拒绝覆盖。Steam 更新到 27020976 后，直接运行新版安装器即可识别并迁移旧安装。

直启时多人存档使用 `%APPDATA%\HypnostasisCoop`，与下文开发者隔离 profile 不同；安装器不迁移或清空任一存档。全队使用同一包，沿用原 Steam 账号即可读原队伍档。

开发者制作安装目录，然后压缩整个目录内的内容：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File installer/windows/steam/Build-SteamBundle.ps1 -Destination .local/steam-bundle
```

验证入口为 `tests/tools/test_steam_install.ps1`，必须传新的仓库 `.local` 测试目录。它复制正版游戏作隔离夹具，验证真实原引擎无 `--main-pack` 启动、Steam API、幂等、恢复、未知文件保护和原安装未变；不等于在 Steam UI 中点击了启动，也不替代跨机真人通关。

下文是独立运行目录的开发者流程；它与上面的 Steam 安装方式并存。

这是开发候选；已通过记录的本机原引擎专项，真人跨网和最终合作通关仍需验收。每台电脑须有自己的正版游戏和正常 Steam 环境。当前只接受 `metadata/game-version.json` 记录的 build **27020976**，不是“兼容任何最新版”；Steam 更新后哈希不符必须先审更新，不能删校验继续装。

仓库包含完整 Mod 覆盖源码和装配工具，**不包含原游戏 EXE、PCK、DLL、贴图、声音、原个人存档或解包密钥**。下述开发者工具从自己的游戏只读复制资源，在另一个新目录生成运行版；上面的一键安装工具则将验证后的运行文件接入 Steam 目录。未修改的原代码和资产由这份游戏提供，因此不能直接把 `patch/` 当完整 Godot 项目运行，也不能用普通下载的 Godot 替代作者自定义引擎。

当前 `main` 已增加大厅内房主选择 2／3／4 人上限（含房主）；两端需用同一新版构建。历史双机候选分支不自动包含这项功能；下文命令使用 main。[设置规则](game/房间人数设置.md)。

## 两台电脑首次联机

两人各自登录自己的 Steam 账号并互加好友，准备 Windows x64、Python 3.11+ 和正式版 Hypnostasis build **27020976**。两台电脑都执行下面的命令。把 `--game` 后的路径换成本机游戏 EXE。已有仓库且有本地开发改动时，可在另一目录克隆这份候选。

~~~powershell
git clone --branch main https://github.com/Rivelloon/hypnostasis-coop.git hypnostasis-two-pc
cd hypnostasis-two-pc
git rev-parse --short HEAD
python tools/build_local.py --game "D:\SteamLibrary\steamapps\common\Hypnostasis\hypnostasis\hypnostasis.exe" --runtime .local/two-pc
(Get-Content .local/two-pc/build.json -Raw | ConvertFrom-Json).patch_sha256
python tools/run_local.py --runtime .local/two-pc --profile steam-playtest
~~~

两端的提交号应相同。按上面命令读取各自 `build.json` 中的 `patch_sha256`，两端应一致。旧测试分支不包含最新经济规则。每台电脑的 `steam-playtest` 都是本机独立的存档目录。再次测试同一提交可直接执行最后一行。

1. 两人都停在主菜单的合作面板，选择「Steam 好友房间」。房主点 **Host**，然后点 **Invite friends**。队友接受邀请，或在好友房间列表点 **Join**。
2. 等双方的房间名单都出现两人。房主点 **Start** 开普通难度新档。两端进入可操作场景后，各自走几步，确认对方能看到自己的移动。
3. 记录停在哪一步：能否看见房间、能否入队、能否一起进图并互见移动。若失败，两人各保留本机这次的 `.local/profiles/steam-playtest/logs/process.log` 和 `godot.log`，并附两端提交号、失败时间及所在步骤，便于对照。

## A. 开发者：Python 3.11+ 构建

在仓库根目录执行，替换自己的游戏路径：

```powershell
python tools/check_repo.py --allow-product-changes
python tools/build_local.py --game "D:\SteamLibrary\steamapps\common\Hypnostasis\hypnostasis\hypnostasis.exe" --runtime ".local\runtime-dev"
```

`--index` 默认 `metadata/game-index-27020976.json`，`--patch` 默认 `patch/`。测试工具可以传入自己的私有 overlay patch。运行目录必须是新的、与源码和游戏目录分开的路径；工具不覆盖已有运行版。输出的 `build.json` 和 PCK 内 `coop_build_manifest.json` 记录原游戏、引擎、原生库和补丁指纹。两端必须由同一源码/游戏组合构建；版本相同但补丁字节不同也会拒绝入队。

启动使用独立存档：

```powershell
python tools/run_local.py --runtime ".local\runtime-dev" --profile host -- --host --mp-port=7777
python tools/run_local.py --runtime ".local\runtime-dev" --profile guest -- --join=127.0.0.1 --mp-port=7777
```

第二条是本机双进程开发示例，跨电脑要换成主机的可达地址。实际 Steam 好友连接代码在 `steam_lobby.gd`，LAN 使用 ENet；本机 LAN 通过不能替代独立 Steam 账号/不同电脑的真实网络验收。游戏内从主菜单进入合作房间；不要从正在进行的单人局强接入。2–4 人使用同一版 Mod。

Python 启动器等待游戏退出，日志和存档位于 `.local/profiles/<profile>/`，不是原版存档。不同玩家用不同 profile，恢复时保留其 canonical 身份，不要随意把两个玩家档混拼。原有正式 Mod 运行目录和原游戏启动选项不会自动切换到这个候选。

## B. Windows 无 Python：制作源码安装包

使用 **Windows PowerShell 5.1**（`powershell.exe`，不是 `pwsh`），系统 .NET Framework 即可。首先在开发者电脑从仓库打包：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File installer/windows/Build-SourceBundle.ps1 -Patch patch -Index metadata/game-index-27020976.json -Destination .local/source-bundle
```

如需中文图形安装/启动/卸载入口：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File installer/windows/ui/Build-UiBundle.ps1 -Patch patch -CoreTools installer/windows -Index metadata/game-index-27020976.json -Destination .local/source-bundle-ui
```

这会在新包本地编译管理工具，并生成 `安装合作版.cmd` / `启动合作版.cmd` / `卸载合作版.cmd`。打包结果在忽略目录里，GitHub 不提交编译 EXE；开发者可以在确认版本之后分发**源码安装包**，不把本机已装配的原游戏资源包上传。

朋友拿到源码包后，在包目录执行（或使用图形入口）：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/Coop-Local.ps1 -Action Install -Game "D:\SteamLibrary\steamapps\common\Hypnostasis\hypnostasis\hypnostasis.exe" -Target "D:\Mods\HypnostasisCoop-dev"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/Coop-Local.ps1 -Action Launch -Target "D:\Mods\HypnostasisCoop-dev" -Profile friends
```

目标父目录应已存在，目标运行目录必须未存在。`ExecutionPolicy Bypass` 只作用于该进程，不改系统策略。源码包检查所有源文件和索引，安装时检查游戏哈希及每个原资源校验值。Steam 初始化不被绕过。启动不会自动修改 Steam 启动参数。

## 更新、存档和防火墙

- 更新用新目录构建，不覆盖正在测试的运行版；先保存旧构建标识和完整队伍档。能否复用旧档以存档 schema 和实际恢复验证为准，不凭“能读 JSON”认定兼容。
- Windows 防火墙按 EXE 路径识别程序。使用稳定且由用户允许的运行入口；不要关闭防火墙，也不要自动给任意新程序放行。新电脑是否弹出许可要实机确认。
- `.local/` 包括运行版、profiles、日志、缓存及本地测试产物，全部被 Git 忽略。原资料从未纳入安装包。

## 卸载

仅 **C# 安装工具创建且带完整安装标记**的目录使用：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/Coop-Local.ps1 -Action Uninstall -Target "D:\Mods\HypnostasisCoop-dev"
```

它只移除标记中精确列出且校验一致的运行文件，保留独立 profiles/存档。运行目录被搬动、有额外文件或文件被改动时会拒绝删除，先检查原因。Python 开发构建没有该卸载标记，不能混用此卸载命令；关闭进程后人工确认 `.local/` 中自己的开发目录再清理。

## 查看原资源

`metadata/game-index-27020976.json` 只含原资源路径、偏移、大小和校验值（19,214 项），不含资源正文。需要检查某个原资源时：

```powershell
python tools/extract_resource.py --game "D:\...\hypnostasis.exe" --resource "res://scripts/example.gdc" --output ".local/reference/example.gdc"
```

路径应先从索引检索；此工具只提取原始字节，不把二进制场景/字节码冒充文本，不提供解密/认证绕过。反编译或转换所需的第三方工具与本地引用文件不属于运行 Mod 的构建依赖，也不应把整份恢复出的游戏上传进仓库。
