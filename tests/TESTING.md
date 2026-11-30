## 27020976 / 1.0.5 整合回归

本轮 `tests/cases/27020976/` 包含 12 组明确作用域用例；使用该 build 的原引擎路径，不能沿用旧 build 的固定 EXE。一个产品运行包供整批使用，私有驱动修改另记，废弃包按 `retire_runtime.ps1` 清理，保留结果和 profile。

跨版本旧档用例必须传 `--resume-from` 指向已验前序目录；新 spec 的 `resume_previous_original_sha256` 仅在 spec 指纹经过审查时有效，不关闭原引擎或产品指纹检查。

当前真人四人档的副本验证使用 `--boss-closure=cold4 --boss-players=4`，读取槽位 0。包含原队员身份的 case/profile-map/profile-manifest 只在 `.local/integration-27020976/`，未加入仓库。需要自行提供自己的副本及对应身份；`--profile-manifest` 必须由已审 case 的 `profile_manifest_sha256` 锁定，每个输入文件仍逐项验 hash，运行时再次复制到独立 profile。禁止指向真实 profile 作输出。该用例按原场景恢复而不主动换图；恢复后冻结 NPC/运动再比对个人数据，不代表自然战斗验收。

验收汇总：`metadata/integration-27020976.json`；安装发行记录：`metadata/release-coop-v1.0.5.json`。

# 如何运行、解释和继续测试

## Boss 奖励与死亡同步：本地候选 1.0.4

最终 B 批次复用同一运行包 `.local/boss-closure-runtime-b` 和输入 `.local/boss-closure-overlay-b`：295 个脚本加载通过；10 组机制回归合计 862 条检查通过。另有 20 项安装、9 项升级、11 项更新协议检查。完整场景、故障注入及证据边界见 [验收记录](../docs/game/Boss奖励与死亡同步修复验收-2026-11-29.md) 与 [版本记录](../metadata/boss-local-candidate-v1.0.4.json)。未发布。

用例在 `tests/cases/27001800/boss-closure-*.json`。复测先验证输入哈希，再运行 `python -B tests/tools/run_case.py --spec <用例> --runtime .local/boss-closure-runtime-b --inputs .local/boss-closure-overlay-b --output <新的证据目录> --execute`。四人冷读依赖本轮停车场四人输出；旧三人冷读依赖用例指定的历史副本，不得用别的档冒充。私有驱动只加入测试 overlay，不加入安装包。

全局身份审查工具为 `tests/tools/audit_source_contracts.py`，使用原脚本目录及本次游戏更新后的覆盖目录；记录 818 个脚本、42 个身份消费者及 8 类 Boss，无未分类项。详细结果见 [审查清单](../metadata/boss-source-contracts-27001800.json)。该扫描不是任意动态行为无缺陷的证明。


## Steam 启动自动更新（coop-v1.0.2）

`tests/tools/test_steam_autoupdate.py` 使用仓库 `.local` 的真实安装副本和独立 profile，替换的只是夹具更新器；验证真实 autoload 的继续、退出交接、错误 nonce、进程退出和确认文件无法写入。退出时恢复原更新器记录，不触碰 Steam 正式目录。

`test_steam_update_protocol.ps1` 验证 nonce、取消、不同 build、错误进程和中断版本记录。`test_steam_update.ps1` 接受旧已安装副本，升级后校验 helper、PCK、备份及卸载；`test_steam_install.ps1` 负责原名无 main-pack 启动及 20 项安装保护。

`test_steam_update_network.py --game <.local 安装副本的 hypnostasis.exe> --output <新 .local 证据目录>` 查询真正的公开 Release；加 `--expect-update` 会把已支持自更新的夹具版本标记降到旧号，以触发真实下载/校验/安装交接。它明确禁止 Steam 重启，不能当作 Steam UI 已验，也不声称真实 1.0.1 自带自动入口。真实 1.0.1→1.0.2 安装升级另测。此工具仅测试当前 Latest 是已安装候选目标时使用，不可拿任意未来 Latest 覆盖未知夹具。

游戏核心不因启动更新改变。`steam-update-cold-3-27001800-a.json` 从前一轮实际通过的三人 checkpoint 副本冷读，保留角色身份；新增源的前序缺失以显式 null 登记，不跳过输入审计。最终 202 产品源/281 脚本加载和三人 30 项冷读结果见 `metadata/steam-auto-update-27001800.json`。旧包、C/D/E 工具差异及失败证据分别记账，不冒充同一二进制的全量通过。



2026-11-28 石板收尾专项：`tablet-focus-3-26923420-a.json` 使用实际公寓门，分别让客机和房主最后提交，检查 `eye.visible`、环境状态、实际 utility 输入和刀具可见性，并读回完成档。不要仅以 `in_focus()==false` 判断交互已完整清理。运行包见本轮元数据；基线 A 不充分断言、B 真实复现与后续修复回归分别记录。详见 [专题](../docs/game/石板提交与交互目标销毁-2026-11-28.md)。

## 2026-11-28 共性奖励事务

新增 `reward-rabbit/card/npc/sacrifice/fault/cold-*-26923420-a.json`，与 `corvid-reward-3`、`economy-core/sources/fault/shops`、`party-loot-rounds`、`pause-load-menu`、`feedback-source-audit-1` 合并验收。当前保留 `.local/reward-tx-runtime-d` 和 `.local/reward-tx-overlay-d`；其他电脑按正常构建流程从合法原版生成，不需要个人存档。逐用例复用这一包，输出独立证据目录，禁止每个测试重新复制完整游戏。

示例：`python -B tests/tools/run_case.py --spec tests/cases/26923420/reward-rabbit-3-26923420-a.json --runtime .local/reward-tx-runtime-d --inputs .local/reward-tx-overlay-d --output .local/reward-rabbit-next --execute`。冷读用 `reward-cold-3-26923420-a.json` 加 `--resume-from .local/reward-rabbit-next`，必须保留同轮逐端身份与槽位 3，不能复制房主档冒充客机。

故障驱动仅丢指定最终确认；产品规则不放宽。NPC 使用实际节点/语义回调，满包槽位保持合法数量；献祭保留原 SLASH 随机出血，确认原结果后才清除私有夹具的出血，以隔离持续掉血对存读数值比较的干扰。C/D 的 199 产品源完全相同，D 只修私有等待与断言；失败历史不删除。来源清单审查：`python -B tests/tools/audit_reward_sources.py --source-dir <本机原始脚本目录>`。边界与全部获验记录见[专题](../docs/game/奖励事务统一修复-2026-11-28.md)和[证据](../metadata/reward-transactions-26923420.json)。


## 2026-11-27 倒地法阵复活扩展

`altar-downed-26923420-a.json` 四端覆盖混合倒地/死亡、不同生命上限、倒地房主由客机发起及重复读档；`altar-downed_failure-26923420-a.json` 双端注入写盘失败、冻结确认和个人快照丢失，检查不复活、不重置倒计时、旧档不变，再验证成功存档。另复用 `altar-failure-26923420-a.json` 回归彻底死亡与提交后恢复失败，及 `feedback-source-audit-1-26923420-a.json` 加载全部脚本。产品代码相同的 B/C 包分别记账，最终保留 `.local/downed-runtime-c` / `.local/downed-overlay-c`，其他电脑按当前源码重建，不需要本机 profile。夹具显式指定场景、死亡和位置，不代表自然通关或跨电脑验收。版本化记录见 [本轮证据](../metadata/downed-altar-26923420.json)。

## 2026-11-27 真人反馈专项

入口 `tests/cases/26923420/feedback-*.json`，同一修订构建一次，逐用例复用同一 runtime/overlay，默认静音无窗口。历史最终包为 `.local/feedback-runtime-m` / `.local/feedback-overlay-m`（M 完整运行包已被后续验收包替代并清理，日志、指纹和存档保留）；其他机器按 `build_overlay.py` 用自己的合法安装重建。使用原流程的隔离起点，具体范围、失败诊断和跨修订证据见 [专题](../docs/game/实测反馈与修复-2026-11-27.md) 与 [指纹汇总](../metadata/party-feedback-26923420.json)。第 3 项切换旁观目标不在本轮修复/验收中。F／G／H 的换区诊断副本仅保留在本地历史证据，最终验收使用默认产品脚本。

## 26923420 第 6 项个人能力

用例 `abilities-two/four/offline/source-audit-26923420-a.json` 共用一份 `.local/abilities-runtime-d` 和 `.local/abilities-overlay-d`。新工具默认沿用固定网络 EXE，只替换本轮 PCK。私有参数为 `--abilities-case=all|cold|offline`、`--abilities-players=2|4`；不要同时传 `--recovery-case` 或 `--material-case`，防止启动另一套驱动。

`abilities-cold-four-26923420-a.json` 用 `--resume-from` 指向通过的 `abilities-four` 输出目录；逐端复制自己的 profile，以自己的身份读槽 2，并读取自己保存的预期状态，不把房主预期值复制给客机。连续两次同进程读档与全新进程读档是不同证据。

示例：`python -B tests/tools/run_case.py --spec tests/cases/26923420/abilities-four-26923420-a.json --runtime .local/abilities-runtime-d --inputs .local/abilities-overlay-d --output .local/abilities-four-next --execute`。

测试使用原 Player、库存 UI、升级回调和整队存读协议；符文、装备、个人状态和较长的精神异常测试计时是声明的夹具，不代表自然取得或原版持续时长。离线用例实际等待原 5 秒时停结束。所有新用例无窗口静音，音画自然程度和网络延迟不在这些断言范围内。产品构建不含私有驱动。

## 26923420 第 5 项恢复收尾

入口为 `tests/cases/26923420/recovery-*-26923420-a.json`，9 组多端专项加 1 组 source-audit。先以 `build_overlay.py` 建立同一套独立输入与运行包，再逐个 `run_case.py --spec <用例> --runtime <同一运行包> --inputs <同一 overlay> --output <新的证据目录> --execute`；不用每组重新打包。全部无窗口、静音、独立 profile。

私有驱动 `party_recovery_closure.gd` 和两个 `recovery_fault_*.gd` 子类保留真实服务状态与 RPC 路径，只丢弃选定应用回执；不改变产品扣物、复活、存盘和原 FS 读档。提交后超时通过推进私有截止时间测试，不宣称实际等待 180 秒。非空仓库通过原 UI 初始化，领奖基线等待全部实际收据；个人库存只排除原 Resource 实例 UUID，不能丢掉槽位、数量或非空收据来凑通过。

已验 C/F 使用相同产品字节；G 仅为新倒地提示增加换行，并回归加载与开场恢复。F 仅加强非空仓库、原 NPC 对话锁及 F8 已读记录的私有夹具。既有通过组不用因私有夹具扩充重跑。[全部结果和历史失败](../metadata/party-recovery-closure-26923420.json) · [首版规则与边界](../docs/game/死亡救援与队伍恢复.md)。

双端操控、修复与集中回归的顺序、卡点停测和关键档备份，见 [AGENTS.md 操作约定](../AGENTS.md#修-bug操控双端和处理卡点)。

## 26923420 第 2 项收尾

用例位于 `tests/cases/26923420/closure-*.json`。先构建独立 overlay/runtime，再按 `run_case.py` 执行区域用例；`*-cold-*` 用例通过 `--resume-from` 指向该区域已通过的输出目录，复制双方自己的 profile。原档不修改。冷启动需使用同一队伍身份，不要用一端档替代另一端。历史诊断用例与最后通过证据分别见 [收尾记录](../metadata/campaign-route-closure-26923420.json)。

所有新用例在 spec 顶层设置 `mute_audio: true`，成员设置 `gpu: false`；`verbose_engine: true` 仅增加原引擎资源清理日志。原生崩溃转储只留 `.local`。来源不同的运行包需要逐项声明前序输入指纹，不能关掉校验。

地图夹具调用原门、电话、Luna、噩梦谜题入口，允许声明的场景与局部站位；不伪造主线资格，不改变敌人、伤害或演出长度。花田原版标记 `in_development`，验收标准是明确拒绝场内保存、旧检查点不变、返回后可正常保存，并非把花田改成完整关卡。

## 26923420 双人存读档

使用独立构建的产品运行包，Steam 客户端保持登录。下列命令从空白配置启动两个无窗口进程，走原开场进入教程，保存并退出，再启动两端从房间读回同一存档。每次选择新的输出目录。

~~~powershell
python -B tests/tools/checkpoint_migration.py --runtime .local/runtime-26923420 --output .local/checkpoint-run
~~~

## 26923420 红药与献祭回归

先用 build_overlay.py 生成独立测试运行包。使用 run_case.py 对 tests/cases/26923420 里的红药及献祭用例分别执行。冷读档用例另传 --resume-from，指定通过的双人献祭用例输出目录；两端使用各自的 profile 副本。[本次三个用例的结果](../metadata/p0-26923420.json)记录了产品包和测试包身份。

## 分层验收

| 层级 | 工具与通过条件 | 不能证明什么 |
|---|---|---|
| 源码工具检查 | Python 静态检查、合成 PCK 自测、manifest 对齐 | 原引擎兼容、联机行为 |
| 原引擎加载 | `source-audit.json`，所有列出的 GDScript 可加载、无脚本/解析错误 | 场景接线、玩法可用 |
| 地图接线 | `wiring-*`，真实地图实例脚本与原节点路径匹配、端点就绪 | 实际机关动作、主线资格、自然通路 |
| 原机制夹具 | 原引擎、真实 2/4 端；声明的地图/物品/局部站位后调用原入口，观察同步与存读 | 自然取得物品、瞄准/走路完整体验、从第一关连续到此 |
| 接续存档片段 | 完整原队伍档、原角色身份和输入 SHA；对真实入口/演出/出口验收 | 未实际走过的连接、前后未连接段 |
| 连续全流程 | 新队伍同一轮起点、连续保存的完整证据链，逐个实际触发必需事件，最终合法结局 | 未测人数、不同队伍选择与延迟环境 |

26923420 的正式版教程队伍从下水道 B 下层的满血分档接到了结局 1。B 下层走廊仍缺自然步行证据，客机从门前局部定位发起原过门交互。C 后走会场、礼拜堂与深渊；硫区及其他结局见各自的分支记录。四人全流程、真人连续操作和复杂跨网环境仍待验。[11 月 27 日验收与边界](../metadata/overnight-party-26923420.json)

## 输入与隔离

### 构建复用与每批清理

同一组打包输入只构建一次，所有相关用例复用同一个 `--runtime` 和 `--inputs`；每次 `run_case.py` 仍使用新的 `--output`，保留独立 profile 和证据。改变用例参数或换存档不需要重新打包；改变产品源码、私有驱动、原游戏或原生库才需要核对并重建。

需要重新组装输入并确认能否复用时：

```powershell
python -B tests/tools/build_overlay.py --output .local/overlay-check --reuse-runtime .local/runtime-current --game "<合法安装的 hypnostasis.exe>"
```

工具核对原游戏、引擎、原生库、完整覆盖清单、实际 PCK 中的输入字节。不同即拒绝，不复制完整包，也不启动游戏。私有构建入口在发现已有三个大于 100 MiB 的 PCK 后拒绝继续堆包；优先复用，或完成当前批次后退役过时包。不要换目录绕过限制。保留当前验收、必要回退和正在诊断的版本即可。

每批结束，先保留并检查 `result.json`、`packed_verification.json`、`packed_inputs`、日志和整队档，再执行（PowerShell 7）：

```powershell
pwsh -File tests/tools/retire_runtime.ps1 -Runtime .local/runtime-old -Evidence .local/finished-case
pwsh -File tests/tools/retire_runtime.ps1 -Runtime .local/runtime-old -Evidence .local/finished-case -Apply
```

第一条仅预览；第二条删除经证据 PCK 哈希匹配的顶层 PCK、游戏 EXE 和 DLL，留下构建与退役记录。不递归删除目录、存档或日志。仅接受本仓库 `.local` 下无重解析点的目录；运行中的包、证据不匹配的包，以及含 `.keep-runtime` 的包均拒绝清理。失败用例的完整证据同样可以支持退役，但原生崩溃仍需调查时应先固定参考包。

源码和证据进入 Git；游戏包、运行副本、显卡缓存留本地。向协作者提供 profile ZIP 时排除 `vulkan/*.cache` 与 `shader_cache/**/*.cache`，保留所有存档、身份和记录，生成新 SHA 清单，不声称去缓存包等于历史整包。旧外部输入清单保持原样；需要自动重放时登记新的去缓存输入，不能关闭完整性校验。

`build_overlay.py` 核对原 143 项生产基线和私有资源哈希，然后输出新的 `patch/`、生产清单、实际打包清单及 overlay 元数据。只在私有 project 插入 autoload；生产目录不变。源码审查清单按实际 overlay 生成，因此不能照搬旧包的“163 脚本”计数。

`run_case.py` 启动前验证实际 PCK 中每一个声明输入的 SHA256/MD5、引擎 SHA 和原生依赖指纹。当前用例须匹配 26923420 的输入基线。26898169 的证据与模板按旧构建保留。运行原 exe/原生 DLL 必须由使用者自己的合法安装在本地构建，仓库不提供这些二进制。

每端独立新 `APPDATA`、`LOCALAPPDATA`、日志。默认新 profile；只有显式 `profile_input` 才复制匹配的旧输入。原 profile 只读，复制到此次 evidence 下再运行；不会写入正常存档。实例仅连接 loopback，所有端使用同一用例端口；多个用例不得共用活动端口，建议串行执行。

接续档用例需要创建一个**本地、不提交 Git** 的 profile 映射，例如：

```json
{
  "camera-idle-26898169-a:host": "<本地原 host Roaming 目录>",
  "camera-idle-26898169-a:guest": "<本地原 guest Roaming 目录>"
}
```

传 `--profile-map <该 JSON>`。目录应恰好符合 `external_profiles_manifest.json` 的所有相对路径和 SHA，并保持用例中的测试身份；还会核验 host 完整档的 envelope checksum。没有该原始输入就记 `MISSING_INPUT`，不能凭坐标、单人档、复制任务标记造出“同一流程”。profile 中可能有本地连接秘密与配置，不应随结果公开上传。

## 可选原生崩溃定位

默认 overlay 不含原 G 的 5 项日志覆盖，因此不是字节级 G 重放。需要研究历史红药崩溃时才显式添加：

```powershell
python tests/tools/build_overlay.py --production-patch patch --output .local/overlay-diag --diagnostic-overlay tests/diagnostics/g --game "<你的 hypnostasis.exe>"
```

其中 4 项生产祖先必须精确匹配；FS 来自原游戏，核验 exact game SHA，并记录原 GDC MD5 与解编译祖先 SHA。没有任意“跳过校验”开关。`--batch-native-diagnostics` 只是驱动参数，不能代替打包日志覆盖。历史含 `native_debug` / `native_attach_on` 的用例还需 `--allow-native-debug`；调试器只捕获本次子进程，dump 留本地，公开前审查敏感内存。默认不附带任何 dump 或密钥。

## 判断失败与继续边界

每个端点都必须：正常退出、未被 runner 终止、具有全部完成标记、无脚本错误、无失败标记；任何端点超时，整个用例不算 PASS。引擎 `ERROR:` 单独记录供审查，不能因断言通过就删掉。runner 的 `FAILED_OR_BLOCKED_REQUIRES_TRIAGE` 不是“已确认产品 bug”。

| 分类 | 典型证据 | 下一步 |
|---|---|---|
| 未执行/撤销 | `not_executed` 或 `TEST_INVALIDATED` | 保留原因，不统计为产品失败 |
| 输入/工具错误 | 无效存档槽、客户端错误 readiness、站位候选不合格、模板缺输入 | 修订私有工具或输入；新 SHA、新用例版本，旧结果不覆盖 |
| 真实前置未满足 | 原剧情资格不成立、原阅读/死亡/焦点阻止入口 | 记录真实资格来源；不写完成 flag 越过 |
| 已确认产品缺口 | 实际合法请求+源因+端间不一致/错误调用链 | 记录复现和受影响入口；在本轮已授权范围内先修复，再集中回归。超出范围时单列待办 |
| 未定位失败 | 超时、焦点/按钮失败、原生崩溃但证据不足 | 只报告第一失败与未测到步骤，避免推断后续全部坏了 |

保留 `run.json`、实际 PCK 输入清单、每端 `process.log` / `godot.log`、状态快照、`result.json`，再形成“首次失败→最后通过断言→没走到的步骤→下一次最小验收”的记录。历史公开索引只包含 SHA 和摘要，不是完整日志替代品。

迁移收集了 87 份 result、79 个原 case_spec 模板，另加 1 个通用源码审查模板；包括多版本、诊断尝试、8 次源码审查及撤销/未执行。这是文件清单，不是 87 个独立玩法或 79 个通过用例。“67+7”是旧人工摘要，不能作为验收分母。G 之后没有新增运行。

`history/case_index.json` 每条含历史实际源 SHA、与当前 G 私有资源的差异和结果 SHA。旧 A–F 中修过 readiness、有效槽、站位与射线条件，不能拿 G 驱动跑旧标签就宣称复现旧失败。接手时复制模板为新的本地 spec，给新 label、保留 `historical_case` 和输入差异，单独记录本次结果。

## 26923420 第 8 项玩家体验

`experience-source-audit-26923420-a.json` 加载原引擎脚本；`experience-two-26923420-a.json`、`experience-four-26923420-a.json` 覆盖中文 UI/输入、原骨架与武器持物、真实装填/蹲下/受伤状态及旁观恢复；`experience-interaction-four-26923420-a.json` 检查原 NPC 对话和商店的个人窗口。私有参数为 `--experience-case=all|interaction`，不要改成 `--material-case`，否则会误启另一套 autoload。

一次构建后复用同一运行包，逐个执行，例如：

```powershell
python -B tests/tools/run_case.py --spec tests/cases/26923420/experience-four-26923420-a.json --runtime .local/experience-runtime-f --inputs .local/experience-overlay-f --output .local/experience-four-next --execute
```

各端均无窗口静音，独立 profile。教程后地图切换、直接给测试枪/弹药、少一发弹匣、1 点伤害及最后的原复活回调均为声明夹具；不是自然取得装备、救援耗材或战斗平衡验收。Windows IME、肉眼字形、穿插及真人手感另见[体验复看清单](../docs/game/玩家操作与界面验收.md)。[本轮证据](../metadata/player-experience-26923420.json)保留初次聊天失败的驱动时序原因及后续通过范围；完整原日志与 profile 留本机 `.local`。

## 26923420 倒地与铜绿法阵复活

使用 `altar_revival_case.gd` 和 `altar-*-26923420-a.json`；参数 `--altar-case=timer|altar|failure|travel`，`--altar-players=2|3|4`。保留原游戏 `PartyRecoveryClosure` 工具，但不传 `--recovery-case`，防止另一个自动驱动启动。`timer` 真实等待 60 秒；其余用例仅在声明的测试刺激中缩短当次倒地剩余时间，不修改产品常量。

一份 `.local/altar-runtime-d` 与 `.local/altar-overlay-d` 共用全部用例。例如：

```powershell
python -B tests/tools/run_case.py --spec tests/cases/26923420/altar-travel-26923420-a.json --runtime .local/altar-runtime-d --inputs .local/altar-overlay-d --output .local/altar-travel-next --execute
```

`travel` 用真实原门令牌解锁和第二次交互，死亡房主与死亡队员随存活客机往返，再由客机打开原铜绿存档菜单；站位使用门附近实际地面和角色胶囊，不要求射线穿过门框。`altar` 包含原生命升级回调，把一人的上限变成 110，验收 55 生命，原背包与回执不变。`failure` 使用真实临时文件打开失败，以及私有保存/读取确认丢失，分别核对未提交与已提交后的恢复责任。

死者仍属于全队加载与保存成员，不能为了让用例通过从名单删除。存活端与死亡端都需要样本；只见房主复活不能判定全队通过。相关证据、驱动字节与失败迭代见[法阵复活增量](../metadata/altar-revival-26923420.json)。旧救援丢回执、复杂存读及开场团灭用例在同包做定向回归；不重刷平地和常规战斗。

固定网络入口：本机可建立 `.local/runner_config.json`，例如 `{"stable_executable":".local/altar-runtime-d/HypnostasisCoop.exe"}`。runner 默认使用此入口，显式 `--executable` 优先；测试包仍取 `--runtime`，EXE 和所有原生 DLL 必须与包的构建指纹完全匹配。固定入口应保留 `.keep-runtime`，不能随着旧包清理删除。Windows 已放行的路径可重复使用，减少新 EXE 路径引发的询问；这不会关闭系统防火墙或改变其他程序许可。其他机器应使用各自已允许的实际路径，配置不提交仓库。


## 2026-11-27 旁观与后续介绍续篇

新增 `spectator-spectator-4-26923420-a`（无窗口四端）和 `spectator-spectator-2-26923420-a`（双端 GPU 静音）。复用一个 runtime；前者验证物理键/备用键、目标死亡与退出、只读视图和生命周期；后者在完成渲染帧后确认截图保存，防止下一条测试命令先关闭画面。纸条使用原 Inspection，电脑房以显式玩家相机起点验证真实笔记本聚焦锚点，不声称原开场已完整播放。

`spectator-audit-1-26923420-a` 只读遍历 PackedScene 属性，不实例化地图玩法；输出 `lesson_sources.json` 保留本地，仓库仅存去除原文后的入口索引。它不证明剧情或地图走通。当前字段/状态和证据见 `metadata/party-observer-26923420.json` 与 `docs/game/旁观交互与后续介绍-2026-11-27.md`。


## 独立构筑经济验收（26923420）

用 `economy-core-2/3/4-26923420-a.json` 覆盖逐人领取、钱包、符号和满包待领；`economy-shops-*` 覆盖个人资格和公共库存；`economy-personal-2` 覆盖真实炼金台及声明的原实体夹具；`economy-loot-2` 覆盖多轮搜刮；`economy-sources-2` 验证脚本发奖、玩家转移和装备尸体的交叉去重。`economy-fault-2` 仅私有驱动丢弃交付回执，`economy-legacy-2` 构造有校验和的旧版本整队档测试迁移。

每次产品/驱动输入不变时共用一个 overlay/runtime，证据目录各自新建。冷读使用 `economy-cold-4-26923420-a.json --resume-from <已通过的四人 core 证据目录>`，复制原整队 profile、沿用所有身份后由新进程读取槽 3；不能重新开局代替冷读。该用例包含经审查的 G→H 两项产品兼容指纹，不可直接用于任意修改后的版本。

数量断言使用原库存语义：非堆叠纱布的一个资源不等于两份独立物品；有数量的发奖用原生可堆叠弹药验证。满包需确认一格物品也放不下，不能仅用两格物品填到失败。上述夹具错误的旧日志保留在验收记录中。

## 2026-11-28 发布前状态复查

`release_review_case.gd` 仅响应 `--release-review-case`，不能与其他 case 参数混用。`lifecycle` 经真实猫头鹰门带倒地队员往返，房主/客机互换救援，再由原铜绿菜单保存复活并验证镜头。`full` 声明注入各人不同的构筑、药效、双货币和十页仓库内容，实际保存、改变未来状态、反复读回；验证不完整库存拒绝和逻辑坏档回退。`cold` 用新的四端进程读取 `full` 的原槽 3，无物品/地图重建夹具。

```powershell
python -B tests/tools/run_case.py --spec tests/cases/26923420/release-review-full-4-26923420-a.json --runtime .local/release-review-runtime-c --inputs .local/release-review-overlay-c --output .local/release-review-full-next --execute
python -B tests/tools/run_case.py --spec tests/cases/26923420/release-review-cold-4-26923420-a.json --runtime .local/release-review-runtime-c --inputs .local/release-review-overlay-c --output .local/release-review-cold-next --resume-from .local/release-review-full-next --execute
```

先按本文前面的流程构建 runtime/overlay，命令中的路径只是本轮复现示例。相同输入共用一包；改变私有夹具也须更新驱动指纹并保留旧证据。冷读要求对应身份及完整 profile 副本，不能用空档重新注入物品冒充。

旧 `PartyRecoveryClosure.same` 对个人钱包按完整 JSON 规范化比较，保留全部字段，避免 JSON 浮点数与原整数的类型差异导致误判。`PartyLootCase`、`EnemyPressureCase` 各自先检查自己的参数，不因继承 EconomyCase 而在经济回归中一起启动。

仓库各空白页由原页签 UI 初始化；要测试非空所有页，先触发每个真实页签，再插入合法的原物品。测试异常时保留首条失败，区分夹具未满足前置与真实存读丢失，不修改产品去迁就夹具。详见 [复查记录](../docs/game/发布前复查-2026-11-28.md)。
