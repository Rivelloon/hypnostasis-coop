# 版本发布与回退

## 本地准备状态（2026-11-29）

`coop-v1.0.4` 已完成本地修复、回归和安装包准备，**用户明确要求暂不推送或发布**。公开稳定版记录仍为 `coop-v1.0.3`，不得把候选写成已上线。候选清单、ZIP SHA 和安装验证在 [release-coop-v1.0.4.json](../metadata/release-coop-v1.0.4.json)。未来发布须先获准并核对远程新提交，再绑定最终提交/标签；代码若变，重新验证受影响部分。当前候选不由 Steam 自动更新取得，手动安装高版本也不会被较低公开版自动降级。


玩家的固定入口：[Latest 安装包](https://github.com/Rivelloon/hypnostasis-coop/releases/latest/download/Hypnostasis-Coop-Steam-Windows.zip)。自动检查使用 `https://api.github.com/repos/Rivelloon/hypnostasis-coop/releases/latest`，匿名访问，无令牌随包分发。

## 版本约定

- 当前稳定版本 `coop-v1.0.3`，原游戏 build `27001800`；发布标签必须为 `coop-vX.Y.Z`。原游戏 build 和 Mod 版本是两个独立字段。
- `installer/windows/steam/SteamInstaller.cs` 的 `ReleaseVersion` 是编译版本来源；构建器写入 `package.json.release_tag`，安装记录也写同一标签。新版本只增不减。
- 每次发布固定一个 Git 提交、一个标签、一个同名附件 `Hypnostasis-Coop-Steam-Windows.zip`；记录附件 SHA-256、大小、受支持游戏 build、验证范围与已知限制。
- 已发布的标签和附件不覆盖重传；修复需要递增补丁号。保留现有 1.0.0、1.0.1，以及以后至少最近三个稳定版本；本轮不删除任何历史 Release。存档资料的历史预发布独立保留，不作为更新目标。
- `main` 可继续开发。候选版设为 prerelease 且不设 Latest；只有通过检查的正式安装包才设为 Latest。公共下载者没有推送权限。

## 发布步骤

1. 拉取并核对队友最新提交；合并后再构建，不能把旧包标成新标签。审查源码差异及许可/来源，不上传原游戏、密钥或真实玩家档。
2. 递增版本，更新 README、安装说明和版本化验收记录。用 `Build-SteamBundle.ps1` 在新目录构建一次；ZIP 根层直接放一键入口和 package.json。
3. 验证：安装/重复安装/卸载、旧安装升级与中断记录、未知文件保护、启动更新握手/取消、匿名 Release 下载大小及 SHA、原引擎脚本加载、受影响存读回归。使用隔离 profile，不把测试档打进安装包。
4. 将实际验收代码推送到 main，按精确提交创建草稿 Release 和新标签，上传已验 ZIP。复核附件 digest、包内 tag、build、文件清单，无原资源/存档。
5. 发布并明确 `make_latest=true`。匿名查询 latest，下载附件复核 SHA。记录 Git 提交/标签、Release/asset ID、校验值和本机证据路径。
6. 保留失败测试证据；退役重复完整运行包，保留复测输入、日志和关键隔离档。不要每个测试重新复制游戏。

## 异常与回退

更新前下载完成并校验，游戏主动退出、进程确认结束后才改文件。安装记录先写可恢复的前后指纹，再原子替换 PCK；旧 EXE 备份不被更新覆盖。旧包仍在时读回旧版本号，允许下次重试。无确认、游戏未退出或文件校验不符均不强改。已损坏且不能确认有效安装时不自动重启。

普通玩家出错先退出游戏，运行当前受支持包重试；需要恢复单人时运行卸载入口，存档保留。原游戏更新到未知 build 时等待适配，禁止把旧 EXE 覆盖新版。

维护者如需撤回玩法改动，发布一个**更高版本号**、包含已知可靠代码的修复版；不要把 Latest 指回低版本并期待自动降级。历史包只用于同一受支持 build 的故障复测，手动降级还需评估该版本能否读取较新存档。只留历史版本不等于承诺任意版本的存档双向兼容。

本次 1.0.2 不改变存档格式与 gameplay 数据。未来涉及格式迁移，必须先增加副本冷读/失败恢复验收，并在 Release 明确兼容范围。


1.0.3 增加队伍地图定位，不改变存档格式。发布验收见 `metadata/release-coop-v1.0.3.json`。旧版真实自动升级可用 `test_steam_update_network.py --expect-update --keep-installed-version` 测试：保留夹具的真实旧版本记录，不降级伪造版本号；仍关闭 Steam UI 重启。
