# 构建、安装和回退

## 玩家：Steam 直接启动安装版 1.0.13

**[下载最新 ZIP](https://github.com/Rivelloon/hypnostasis-coop/releases/latest/download/Hypnostasis-Coop-Steam-Windows.zip)** · [历史正式版](https://github.com/Rivelloon/hypnostasis-coop/releases)。当前包适配 Steam build **27107930**。源码 main 与正式 Release 分开；提交代码本身不会触发玩家更新。

1. 更新正版 Hypnostasis，退出游戏，完整解压 ZIP。安装需要 Windows x64、系统自带 .NET Framework，按系统提示授予安装权限；不需要 Python、Git 或 GitHub 账号。
2. 双击“一键安装.cmd”。旧 1.0.2／1.0.3／1.0.4／1.0.5／1.0.6 不必先卸载；安装器校验已知旧安装后迁移。Steam 更新已覆盖旧入口的情况也由已知版本迁移规则处理；未知或被其他软件改动的文件会拒绝覆盖。
3. 设置时需要退出 Steam，防止 Steam 退出时覆盖配置。先结束其他游戏和下载，再按安装窗口提示退出 Steam；安装器不会强杀 Steam。
4. 安装完成后重新打开 Steam，点正常的“开始游戏”。合作大厅应显示 **v1.0.13**。全队升级到相同版本再入房。

正确安装过 1.0.7 至 1.0.12：退出游戏后从 Steam 正常启动，联网自动获取 1.0.13，无需重复安装。还在更早版本：直接运行 1.0.13 一键安装完成入口迁移，不用卸载或逐版升级。**安装后可以删除 ZIP 和解压文件夹，不创建桌面快捷方式。** 正常运行需要保留安装器放入 `%LOCALAPPDATA%\HypnostasisCoopLauncher` 的维护程序和缓存。

## 自动更新与原游戏更新

Steam 启动选项会变为指向持久 `SteamBridge.exe` 的包装命令，转交 Steam 原来的 `%command%` 和普通参数。不要手动清空这条选项；清空会直接启动单人版。其他启动器、已有 `%command%`、`--main-pack` 或 `--path` 有冲突时会拒绝覆盖，需要先处理原自定义配置。

入口按原 EXE SHA-256、Steam build 和原生组件校验当前缓存，查询公开正式 Releases 的 `compatibility.json`，只选择匹配当前原游戏的版本。下载 ZIP 并核对大小、SHA，调用新版自带构建器从本机正版资源生成外置 PCK，校验完成才切换；随后用真实原 EXE 加载它。不会递归请求 Steam 再启动，也不在游玩中更新。

**Steam 原游戏更新或验证完整性可以正常进行。** 新架构不再依赖改写原 EXE，维护程序不在游戏更新管理的目录内。若已有对应适配版，下一次启动会自动获取；若尚未适配，提示等待，不拿旧 Mod 强行运行。断网只允许继续仍匹配本机原游戏的有效缓存。未来仍需维护者发布适配包，不能承诺所有未知原版改动自动兼容。

1.0.7 发布时实测 Steam 正常启动、账号初始化、大厅 v1.0.7 和创建/离开 Steam 房间通过。Overlay 的 Shift+Tab 没有观察到打开，跨电脑邀请、第二账号加入没有在本轮重验；不能把本机测试当作这些项目已通过。详细边界见 [验收记录](game/Steam持久启动入口验收-2026-11-29.md)。

## 文件、存档与卸载

- 原游戏 EXE、DLL 留给 Steam 管理。首次迁移会通过原有校验逻辑恢复旧 Mod 替换的 EXE、移除旧同目录 PCK；不是覆盖新版原游戏以维持旧 Mod。
- 维护程序、已验证安装源和 PCK 缓存位于 `%LOCALAPPDATA%\HypnostasisCoopLauncher`。预留约 6 GB 临时空间；正常保留当前与上一代完整缓存，单代约 1.7 GB。旧执行器仍运行时所在代也暂留，之后校验清理更旧的自有文件。
- 合作存档仍为 `%APPDATA%\HypnostasisCoop`。1.0.10 保留整体存档结构、身份、奖励、个人经济和禁用时停政策，并保留 1.0.8 的生命恢复修复；新原作未开启的盐自动存档与硫磺商店继续关闭。安装和卸载不读取、改写、删除战役存档；原房主、原账号、原队伍槽位继续。压缩包不附存档。
- 卸载可用解压包里的“一键卸载恢复单人.cmd”，或按 Win+R 打开 `%LOCALAPPDATA%\HypnostasisCoopLauncher` 后运行“卸载联机Mod.cmd”。按提示退出 Steam，恢复此前启动选项；用户后来手动改过的设置不会强制覆盖。缓存保留供重装复用，存档保留。
- 更换 Windows 用户、使用此前未配置的 Steam 账号、重装 Steam 或手动删除启动选项时，重新运行安装器配置。游戏库路径由 Steam 每次传入，不写死旧位置。

仓库公开可阅读和下载；直接写入仍仅限维护者。发布、兼容元数据与回退见 [版本管理](RELEASING.md)。

## 开发者：制作与验证安装包

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File installer/windows/steam/Build-SteamBundle.ps1 -Destination .local/steam-bundle
```

ZIP 根层放一键入口和 package.json；只分发 Mod 源、索引及自制工具，不上传原游戏资源。`tests/tools/test_steam_bridge.ps1` 验证隔离安装、旧版迁移、外置原引擎启动与卸载；`tests/tools/test_steam_bridge_update.ps1` 验证兼容选择、失败保留与实际下载执行器构建。后者需要前者生成的 active.json 以及待发布 ZIP。使用 Windows PowerShell 5.1；只在 `.local` 夹具内运行。旧 `test_steam_install.ps1` 面向 1.0.6 及以前，不可作为新架构的完整验收。

下文为独立开发运行目录，不是玩家安装必须步骤。每台电脑有自己的正版游戏；不使用普通 Godot 替代作者自定义引擎。不包含原游戏 EXE/PCK/DLL、资源、原个人档或解包密钥。

## 两台电脑首次联机

两人各自登录自己的 Steam 账号并互加好友，准备 Windows x64、Python 3.11+ 和正式版 Hypnostasis build **27107930**。两台电脑都执行下面的命令。把 `--game` 后的路径换成本机游戏 EXE。已有仓库且有本地开发改动时，可在另一目录克隆这份候选。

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

`--index` 默认 `metadata/game-index-27107930.json`，`--patch` 默认 `patch/`。测试工具可以传入自己的私有 overlay patch。运行目录必须是新的、与源码和游戏目录分开的路径；工具不覆盖已有运行版。输出的 `build.json` 和 PCK 内 `coop_build_manifest.json` 记录原游戏、引擎、原生库和补丁指纹。两端必须由同一源码/游戏组合构建；版本相同但补丁字节不同也会拒绝入队。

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
powershell.exe -NoProfile -ExecutionPolicy Bypass -File installer/windows/Build-SourceBundle.ps1 -Patch patch -Index metadata/game-index-27107930.json -Destination .local/source-bundle
```

如需中文图形安装/启动/卸载入口：

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File installer/windows/ui/Build-UiBundle.ps1 -Patch patch -CoreTools installer/windows -Index metadata/game-index-27107930.json -Destination .local/source-bundle-ui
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

`metadata/game-index-27107930.json` 只含原资源路径、偏移、大小和校验值（19,259 项），不含资源正文。需要检查某个原资源时：

```powershell
python tools/extract_resource.py --game "D:\...\hypnostasis.exe" --resource "res://scripts/example.gdc" --output ".local/reference/example.gdc"
```

路径应先从索引检索；此工具只提取原始字节，不把二进制场景/字节码冒充文本，不提供解密/认证绕过。反编译或转换所需的第三方工具与本地引用文件不属于运行 Mod 的构建依赖，也不应把整份恢复出的游戏上传进仓库。
