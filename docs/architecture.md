# 联机架构与代码入口

## Steam 安装与更新入口（1.0.7 起）

运行链路为：Steam 正常开始按钮 → `%LOCALAPPDATA%\HypnostasisCoopLauncher\SteamBridge.exe` → 当前版本的 `SteamLauncher.exe` → 校验/更新外置 PCK → Steam 传入的原游戏 EXE。此层负责安装和资源选择，不参与游戏内的世界、物品或存档裁决。

- [SteamLaunchOptions](../installer/windows/steam/SteamLaunchOptions.cs)：按 Steam 账号读取、保存和恢复该游戏启动选项；保留原普通参数。第一次迁移需要退出 Steam 后配置，后续普通更新不重写选项。
- [SteamBridge](../installer/windows/steam/SteamBridge.cs)：固定引导器，通过带 SHA 的 worker.json 转发原 EXE 与启动参数；玩家电脑上这份入口不随普通 Mod 更新替换。协议当前为 1。
- [SteamBridgeWorker](../installer/windows/steam/SteamBridgeWorker.cs)：按原 EXE/build/原生组件校验缓存，读取公开 Release 的 compatibility.json，下载匹配包，调用**新包执行器**构建，验证后提交 active/worker 指针，保留 previous。资源来自玩家本机正版安装。
- 原游戏 EXE/DLL 留给 Steam 管理，外置 bundles/runtimes 不在 Steam 游戏更新目录内；真实存档仍位于 `%APPDATA%\HypnostasisCoop`，更新器不读取或改写它。缓存和解压安装包是不同目录，装好后解压包可以删除。
- 旧 1.0.6 及以前首次用安装器迁移，已知旧文件经校验恢复；未知原游戏没有适配版时拒绝加载旧 Mod，不能靠移除校验强装。

后续开发者先读 [通用发布步骤、构建命令与兼容合约](RELEASING.md#合作者制作后续版本)。只推 main 不会推送到玩家；正式 Release 必须同时提供 ZIP 和 compatibility.json，并用已发布旧执行器验证更新。实现边界见 [验收记录](game/Steam持久启动入口验收-2026-11-29.md)。

2026-11-28 经济架构更新：`PurchaseCoordinator/TeamWallet v2` 在房主持有按稳定身份区分的银币、圣甲虫、交易和商店账；`CampaignItems` 管逐来源物资、固定随机结果、暗球资格及个人炼金/饮品状态；`SharedItems` 继续管首次流程装备与待领。世界账与个人回执一起由 `MPSaves` 提交；`NetWorldState` 不得覆盖这些专管的个人字段。[协议、迁移及证据](game/独立构筑经济收尾.md)。历史团队钱包描述已被本段取代。

这是把 Hypnostasis 原单人流程适配为 2–4 人合作的工程。它在原游戏的 Godot 运行环境中加载覆盖脚本和联机节点，目标是实际游戏内共同推进；不是重新实现一个独立游戏，也不是只同步几个人形模型的演示。当前实现与验收边界见[当前状态与路线图](../docs/status-roadmap.md)。

## 运行与资源覆盖

原运行环境为 Godot 4.5 定制构建。当前适配的游戏构建号是 `26898169`；应以实际构建清单及引擎、原包、补丁、原生扩展指纹为准，不能只凭版本名称判断两个客户端兼容。[ModVersion](../patch/scripts/coop/mod_version.gd)定义兼容字段，[MPSession](../patch/scripts/mp/session/mp_session.gd)及房间接入层执行连接逻辑。

`patch/` 对应游戏的 `res://` 资源覆盖布局。有两类接入方式：直接覆盖原资源路径下的脚本，以及由 [LevelInjector](../patch/scripts/mp/session/level_injector.gd) 在实际场景节点上替换脚本、增加同步节点。后者维护原脚本到适配脚本的 `SWAPS`，并对部分特殊实例使用精确路径规则。世界内的通用节点包括 `NetPickups`、`NetThrowables`、`NetWeapons`、`NetWorldState`、`NetSounds`。

适配通常继承原脚本，保留作者的交互、事件链、动画和持久字段；只有确定的多人断点增加专用协议。直接覆盖脚本仍需逐项保留原行为。仅修改一个同名脚本并不保证真实实例已使用它，必须检查实际节点脚本、继承实例和注入时机。此仓库不等于完整原游戏资源工程；本地资源准备和构建步骤以维护者发布的仓库说明为准，不要猜测缺失文件的替代内容。

## 会话与网络

```mermaid
flowchart TD
    O[本机原游戏与版本索引] --> B[独立本地构建]
    P[patch 覆盖源码] --> B
    B --> S[Bootstrap / MPSession]
    S --> T[Steam 好友房间 / ENet]
    S --> I[LevelInjector 真实场景接线]
    I --> W[房主共享世界与敌人]
    I --> U[个人玩家与队友代理]
    W --> Q[事务 / 唯一消费与提交]
    U --> Q
    Q --> C[完整队伍检查点]
    S --> G[旅行 / 加载 / 剧情屏障]
    G --> C
```

采用房主作为服务器的合作会话，目标队伍人数为 2–4。客户端发送操作意图，房主对共享世界的重要改变进行资格校验、排序和提交；不是每个客户端各跑一份互不约束的单人进度。

存在两种传输接入：[SteamLobby](../patch/scripts/mp/session/steam_lobby.gd) 使用 `SteamMultiplayerPeer` 和好友房间；[MPSession](../patch/scripts/mp/session/mp_session.gd) 提供 ENet 主机/地址连接，并结合 [LANAuth](../patch/scripts/coop/lan_auth.gd) 与 [CampaignAdmission](../patch/scripts/coop/campaign_admission.gd) 管理接入。Steam 路径依赖原生类和 Steam 环境可用。代码存在不等于真实跨电脑网络已验收，本机多进程结果不能代替好友安装测试。

RPC 的临时 peer ID 与存档里的稳定玩家身份不是同一概念。发奖账本、物品归属、完整队伍检查点和特殊区域返回记录使用稳定身份；连接 ID、世界实例和事务代次用于拒绝过期操作。不能拿某次连接的 peer ID 当永久角色身份。

## 玩家、敌人与共享世界

| 层 | 责任与代码入口 |
| --- | --- |
| 玩家本地行为 | 保留原第一人称操作、个人背包与相机；不要求把原单人 Player 节点直接克隆为其他真人。 |
| 队友表示 | [RemotePlayer](../patch/scripts/mp/session/remote_player.gd) 接收队友状态并驱动第三人称身体、姿态和标记；角色外观与战斗判定必须分别核对。 |
| 敌人 | [NpcNet](../patch/scripts/mp/npc/npc_net.gd) 在房主侧协调原敌人行为和多人目标，向客户端同步表现、生命与关键状态；远程目标代理让原感知/攻击能指向真实队友。 |
| 通用世界状态 | [NetWorldState](../patch/scripts/mp/world/net_world_state.gd) 处理适用的持久状态与事件；专用协议拥有的节点通过自身同步边界避免重复执行。 |
| 倒地与救援 | [PartyLife](../patch/scripts/coop/party_life.gd) 维护限时倒地/最终死亡与随队状态；铜绿法阵提交完整复活档后统一加载。[RescueCoordinator](../patch/scripts/coop/rescue_coordinator.gd) 管理队伍救援相关状态；不能用换图或恢复相机顺便复活倒地玩家。 |

房主权威不意味着所有内容都应全队化。例如 Gehenna 的特定 mannequin 保留原个人幻象威胁，没有宣称它已成为共享 `NpcNet` 敌人。普通敌人与 Boss 的多人目标适配也不意味着可以改掉原弱点、资格条件或阶段顺序。

## 物品与事务

[SharedItems](../patch/scripts/mp/session/shared_items.gd) 与 [RewardLedger](../patch/scripts/coop/reward_ledger.gd) 管理受支持装备的个人领取资格和回执。回执必须与实际收到装备的个人背包一起保存，避免重连重复领取或先记账后丢物。普通消耗品、任务药剂和共享钥匙不能套用同一复制规则。

[SharedProgress](../patch/scripts/mp/session/shared_progress.gd) 投影知识、配方和钥匙链等共享进度。它并非所有消费的全局防回滚账本；不能假定任何旧快照都不可能恢复已消耗钥匙。种子、令牌等局部消费仍需按现有协议串行、等待队伍就绪、核对实际数量并封闭存档边界。

[QuestConsumption](../patch/scripts/coop/quest_consumption.gd) 提供可复用的交付协议：请求、选择合格供物者、真实扣物、提交、确认；未确认结果进入完整检查点恢复，不能猜测退款。绳子、献祭槽、红绿药在原资格上做窄扩展。红绿药只允许原选择交付的请求者供物；允许队友供物的机制也必须遵守其明示同意和原物品条件。共享任务结果不等于全队各自喝过一次药。

## 旅行、加载、剧情与存档

[TravelCoordinator](../patch/scripts/coop/travel_coordinator.gd) 负责共同旅行的同意与状态；[TransitionGate](../patch/scripts/coop/transition_gate.gd) 和 [StoryTransitionPolicy](../patch/scripts/coop/story_transition_policy.gd) 校验实际源事件及目的地。原动画或计时结束只是一个条件，不应绕过已批准的共同旅行。

[SceneBarrier](../patch/scripts/coop/scene_barrier.gd) 等待队伍载入；[WorldReadiness](../patch/scripts/coop/world_readiness.gd) 检查确切世界实例、玩家恢复和屏障。`World != null` 或路径相同不等于可以开始交互。共同剧情通常需要准备、开始、各端作者演出完成及最终确认等边界；个人阅读窗口不应被队友抢走。结局专用协议见 [EndingSequence](../patch/scripts/coop/ending_sequence.gd)。

[MPSaves](../patch/scripts/mp/session/mp_saves.gd) 使用完整队伍检查点，保存世界缓存、稳定成员与各自个人状态等。当前存档 schema 为 3。[CheckpointStore](../patch/scripts/coop/checkpoint_store.gd) 使用校验、临时文件及备份保护本地检查点写入；这不等于所有写盘/断线情形都已通过验收。恢复成功应以每人的真实恢复与释放确认判断，不能只等房主画面出现。

常驻根服务用于跨世界保存事务责任；场景节点则会离开场景树并销毁。两者生命周期不同。对象仍有效、`WeakRef` 仍能取回、`Util.World()` 仍指向旧对象，都不能证明节点仍在树内或仍有 `multiplayer`。红药转场已确认的崩溃正来自这一边界，详见[当前状态](../docs/status-roadmap.md)。

## 阅读顺序与证据边界

建议先读本页及[设计原则](../docs/design-principles.md)，再读会话、注入、存档、旅行四条主线，最后进入具体地图适配。上面的链接是实现依据，不是全部行为通过测试的证明。任何新结论都应同时记录代码版本、实际前置、触发方式、队伍人数、各端结果及未覆盖范围。
