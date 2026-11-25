# 当前状态与接续路线图

本页以最新 G 批次七项测试（下称 G7）和已保存的 F/E 证据为依据。**真实连续流程尚未完成，当前不是可宣称朋友安装后完整通关的成品。** 独立机制可以通过，但不能把多个独立输入拼成一条已经跑通的主线。

当前游戏构建为 `26898169`，产品候选为 **143 个源码文件**；99 源版本是历史正式基线，不能作为这轮开发的最新候选。143 是源码集合计数，不是全部原游戏文件数，也不是完成百分比。测试包还包含私有驱动或诊断覆盖，不能混入默认产品。仓库中的确切内容应与维护者归档的源码及构建指纹一致，兼容定义见 [ModVersion](../patch/scripts/coop/mod_version.gd)。

**当前授权只包括整理共享工程、源码和文档。产品修复仍需用户明确批准；已经写出的修复草案、诊断覆盖和建议均不等于已合入、已部署或已验证。** 建立 GitHub 工程没有解除这一限制。

## 状态含义

| 标记 | 含义 |
| --- | --- |
| 源码已实现 | 候选里有实现；不能据此推断真实场景通过。 |
| 实测通过 | 仅在指定版本、人数、输入和断言范围内通过。 |
| 受阻 | 用例实际停在某一步；后续未运行，不提前归因。 |
| 未测 | 没有当前版本该范围的执行证据。 |
| 待修 | 已确认产品缺陷，尚未获准修复或尚未完成批准后的验证。 |

最新汇总应随仓库测试资料一起保存为 `tests/history/latest_seven_results.json`，完整历史索引为 `tests/history/case_index.json`。这些是迁入仓库的历史记录，不表示接手者已重新执行。必须保留断言通过时仍出现的引擎错误，不能把 `PASS` 写成“日志无错”。

## G7：优先采用的最新事实

七项共 **3 项在声明范围内通过，4 项失败或受阻**。这些用例使用正常教程初档与明确的地图、位置或物品输入；没有据此宣称自然探索取得所有前置。

| 用例 | 当前状态 | 实际已经测到 | 尚未测到或下一步 |
| --- | --- | --- | --- |
| `rope-two-wells-26898169-c` | 实测通过 | 两井绳索供物、共享安装、个人取消/确认、上下井、部分和完整存读。 | 不包括自然取得绳索及连续到达花园。保留此回归。 |
| `battery-refund-rejoin-26898169-b` | 受阻，未归因 | 双人初始整档、发电机场景与交付服务就绪。 | 接近原交互点的操作失败；退款、三次供电、掉线重连都未测到。先检查测试操作和真实落点，不能直接改产品退款。 |
| `venue-psyche-4-26898169-c` | 实测通过 | 四人不同按钮并发、错误顺序重置、正确解谜、未解/已解整档。 | 不包括自然瞄准或会场连续探索；保留并发与奖励去重回归。 |
| `venue-rings-2-26898169-c` | 受阻，未归因 | 场景就绪，原接口操作检查通过。 | 房主取得焦点和操作权确认失败；旋转、交接和恢复未测到。 |
| `venue-sorrow-2-26898169-b` | 实测通过 | 原问答、最终个人阅读期间拒存、原结束演出、整档、原出口到会场。 | 不等于整个会场篇连续通关。 |
| `venue-chapel-earned-2-26898169-b` | 受阻，未归因 | 原 Sorrow 问答、跨图实际点满 8 次香、双方礼拜堂资格。 | 资格后的共同保存失败；后续共同剧情、下沉和深渊出口没有测到。 |
| `alchemy-original-chain-26898169-a` | 部分实测，受阻未归因 | 原血坛只对供血者扣血取血；共享安装、金材料竞争与保留、部分整档恢复、安装预算。 | 原配方按钮操作随后失败；完整红绿药产出、最终个人归属及完成档未测到。自然 Vicar 战斗/采矿也不在此输入范围。 |

## 可直接接续的工作单

下面的优先级是推进顺序建议，不是修复授权。先核对当前冻结版本和用例证据，再判断是否需要调整测试输入、补充只读观测，或提出产品改动。

| 优先级与工作 | 状态 | 具体入口 | 依赖与下一步 | 验收条件 |
| --- | --- | --- | --- | --- |
| P0 红药邀请转场崩溃 | 源码已实现；根因确认；待修 | [红药常驻服务](../patch/scripts/coop/acolyte_red_elixir_transactions.gd)、[acolyte 适配](../patch/scripts/mp/world/cultist_acolyte_mp.gd)、[交付父协议](../patch/scripts/coop/quest_consumption.gd) | 四端实际交付/同意后崩溃。常驻服务继续调用离树但尚有效的 NPC，`coop_poll` 访问空 `multiplayer.is_server()`；原生指令和 F 日志已相互确认。获准后对来源/所属 World 树内有效性做最小统一修复，不能改原 1 秒或删除任务。 | 同一四人用例唯一供物扣除不变；原同意后到达 sulfur3；NPC 原缓存/门剧情正常；整档恢复；离树窗口无原生崩溃。 |
| P0 献祭合法存档恢复 | 源码已实现；产品缺陷确认；待修 | [献祭适配](../patch/scripts/mp/world/prop_offering_altar_mp.gd)、[槽位](../patch/scripts/coop/offering_slot.gd)、[交付服务](../patch/scripts/coop/offering_transactions.gd) | JSON 合法整数可能还原为浮点，严格类型判断拒绝有效槽位。真实三槽、去重、原 2+2 秒与种子终态已有证据，但部分/完成档恢复失败。修复需批准，保留损坏数据拒绝。 | 1/2/3 槽整档恢复一致、不重扣、不重复奖励；非法、非整数、越界数据继续拒绝。 |
| P1 电池用例前置 | 受阻；退款/重连未测 | [发电机适配](../patch/scripts/mp/world/prop_parking_generator_mp.gd)、[交付协议](../patch/scripts/coop/quest_consumption.gd) | 先读 G7 `approach` 失败收据与真实几何；定位是摆位/操作前置还是产品拒绝。产品未触及部分不可先修。 | 原交互点实际成立；之后真实退款、三次原供电/镜头、整档和断线重入逐项有结果。 |
| P1 三环焦点交接 | 源码已实现；取得操作权受阻 | [三环控制器](../patch/scripts/mp/world/prop_contraption_occult_spin_mp.gd)、[环适配](../patch/scripts/mp/world/occult_ring_mp.gd)、[租约服务](../patch/scripts/coop/valve_transactions.gd) | 读取 G7 原焦点状态、操作者身份、lease/ACK 与原视角前置；不能跳过合法持有者校验。 | 房主合法取得焦点，未完成角度由队友接续；合法求解、重复请求及整档恢复一致。 |
| P1 礼拜堂资格后的保存 | 源码已实现；资格实测通过；后续受阻 | [礼拜堂适配](../patch/scripts/mp/world/sequence_chapel_mp.gd)、[原路径覆盖](../patch/scripts/sequence/sequence_chapel.gd)、[MPSaves](../patch/scripts/mp/session/mp_saves.gd) | 保存失败原因尚未深挖；先看真实回调和各服务 busy/阅读/恢复状态，不能直接放宽保存规则。保留实际 Sorrow+8 香资格输入。 | 完整资格档成立；个人对话和共同准备、原演出/下沉、深渊实际出口、稳定恢复闭合。 |
| P1 炼金配方末段 | 源码已实现；安装部分通过；配方受阻 | [炼金台适配](../patch/scripts/mp/world/prop_alchemy_altar_mp.gd)、[材料安装服务](../patch/scripts/coop/alchemy_install_transactions.gd) | 从 G7 真实已安装材料和按钮操作收据继续；明确焦点、按钮身份与原选料前置，不直接发成品代替配方。 | 原红配方与绿配方实际产出；只归调配者；队友不自动获药；完整存读不重发、不恢复已消耗材料。 |
| P1 图书馆 Wrath 生成 | 源码已实现；范围遗漏确认；待修 | [Wrath 适配](../patch/scripts/mp/world/venue_wrath_mp.gd) | 源场景白名单遗漏 library，客机实际触发不等于共享敌人正确生成。获准后补真实实例范围，保留原生成/AI。 | 客机触区后房主正确处理一次；各端敌人/一次性事件一致，存读不重复生成。 |
| P1 根 RPC 端点注册 | 部分入场可复现错误；待修 | [MPSession](../patch/scripts/mp/session/mp_session.gd)、[Valve](../patch/scripts/coop/valve_transactions.gd)、[DarkAltar](../patch/scripts/coop/dark_altar_transactions.gd) | 部分快端在另一端建立根服务前发欢迎请求；重试恢复不等于没有缺陷。预注册方案/草案不算已加入当前 143 源。 | 相同版本快慢载入、重新加入时根路径一致可用；原 hello/epoch/恢复规则不被绕过。 |
| P1 Gehenna 个人返回位置 | 主协议已有通过；近距离输入缺陷确认；待修 | [TransitionGate](../patch/scripts/coop/transition_gate.gd)、[SceneBarrier](../patch/scripts/coop/scene_barrier.gd)、[SpawnPlacement](../patch/scripts/coop/spawn_placement.gd) | 个人原 pose 已应用，却被通用入口分散再次移动约 1 米。分开 2 米的 F 用例通过不是对此修复。先明确个人返回和普通入口集合的区别，再批准改动。 | 原近距离 c 输入仍须回到各自记录位置；分开输入两次不同来源也继续通过；不改合法地面/正常门口安全摆位。 |
| P2 绿药/同类生命周期回归 | 源码已实现；不能当作已确认红药同类崩溃 | [绿药服务](../patch/scripts/coop/afflicted_elixir_transactions.gd)、[afflicted](../patch/scripts/mp/world/afflicted_mp.gd) | 绿药虽有同形根轮询，但空阶段或离树退休时的 failed 状态已有间接保护。统一 guard 不应阻断原 NPC 被禁用后的结束 ACK。 | 原个人阅读、原 2 秒开墙、唯一扣除、终态 ACK、整档仍正常；空闲离场与活动期恢复责任保留。 |
| P2 读档空 body 警告 | 已复现；Water 为强源码候选，非原生栈确证 | 保存/加载及实际 Water 实例 | 不能把它与已确认的红药空 multiplayer 崩溃混为一谈；待批准后核有效玩家/同世界边界，不改伤害与间隔。 | 相同整档案例无新增空 body 调用，原水体行为不变。 |

## 已有后期机制证据及明确限制

| 内容 | 当前证据 | 尚不能宣称 |
| --- | --- | --- |
| 洞穴开场 | `late-cave-intro-26898169-a` 通过：个人阅读等待、真实退出取消、原完整链、全部终点确认及完成档不重播。入口：[Trigger 适配](../patch/scripts/mp/world/cave1_intro_trigger_mp.gd)。 | 自然抵达、演出中死亡/掉线、spook 清理与全部洞穴回环。 |
| 深渊 2 | `late-abyss2-2-26898169-c` 通过：真实进区、原释放整链、并发排序、完成整档。入口：[ambush](../patch/scripts/mp/world/abyss2_ambush_trigger_mp.gd)。 | 从 abyss1 连续到 abyss3，以及 3–4 人所有交错。 |
| 灯塔种子 | live grow 与 planted-save 两用例通过，分别验证真实植入/下层触发及原加载即生长规则。入口：[seed](../patch/scripts/mp/world/prop_lighthouse_seed_mp.gd)。 | 自然献祭取得种子、火堆资源条件、楼梯/梯子完整路线、提交中断线。 |
| Gehenna | F 分开输入完整两次不同来源/new context 通过；内部首次头部提交与整档恢复已有通过。入口：[state](../patch/scripts/coop/gehenna_state.gd)。 | 近距离 c 已知返回缺陷消失；双方理智 100 封顶的用例不证明只给触发者收益；mannequin 无 NpcNet/held 状态不证明追逐、捕获或救援。 |
| 猫头鹰令牌门 | 原 token 解锁、唯一消费、解锁整档通过。入口：[void door](../patch/scripts/mp/world/door_teleport_void_mp.gd)。 | 新 roundtrip 用例停在前置摆位/健康检查，不能声称第二次进门与原返回绑定已通过。 |
| 三个结局 | 三个中文原演出、共同准备、各人末尾确认、credits 和前置主档保护通过。入口：[ending](../patch/scripts/coop/ending_sequence.gd)。 | 自然 abyss4 三分支资格、完整通关、ending3 额外 dark-beast 分支；后者需要真实取得资格的完整档。 |
| 深渊 3 Truth | 有 **旧构建 26860375** 的双人/四人阶段与恢复证据；源码沿用专用协议。入口：[truth](../patch/scripts/coop/abyss_truth_sequence.gd)。 | 当前构建 26898169 的完整 Truth 回环通过；旧阶段档需先做兼容核对。 |
| 洞穴死亡计数 | 有 **旧构建 26871657** 的实际原死亡链、旧包不回退及单独恢复尾段证据。 | 当前版本所有洞穴战斗/回环通过；旧 evidence 本身也不是自然连续通关。 |
| 公路、花田、世界时钟及部分支持图 | 有源码审查，部分有实际双端地图装载/接线证据。 | 真实特殊机关、Boss 资格、全部返回边或整章完成。`deep_forest1` 虽复用 highway 脚本，不能自动套用公路挑战结论。 |

## 连续流程与交付依赖

P1 的连续主线接续依赖完整合法队伍档。硫区首次入口是 sewer3 东门进入 sulfur_pit1，不能拿红药邀请代替首次资格链。硫材料需要原 Vicar 死亡事实及返回后真实矿镐资格；共享安装与个人配方应保留 G7 已证实部分，再完成受阻末段。主线修复与后续验证不能通过写入死亡、任务、结局标志来跨越。

P2 的后期连续接续需依次封闭真实前置与返回边：会场原资格到礼拜堂/深渊，Truth 阶段到审判，原分支到结局；洞穴、惩罚区域和 hub 回环按作者真实边接回。分支依赖图应从实际门/事件获得，不能假设每个命名区域线性串联。缺少前置时可以独立 fixture 测模块，但应保持独立存档，不生成假的“下一连续档”。

P3 才是可安装交付和体验调整：当前冻结源码的兼容/安装回退、真实跨电脑 Steam 或 LAN、2–4 人队伍、掉线重入/整档、中文界面与真人整段合作。原流程稳定后再根据真人反馈调多人压力和资源；不可把 Bot 表现用于替代这一阶段。

接手者的第一个动作应是核对 G7 汇总、当前 143 源指纹和当前授权，选择表中一个有明确输入与验收条件的工作项，记录它的负责人和改动范围。**不要恢复旧 99 源继续开发，不要把私有测试 overlay 当产品，不要在未批准时合入任何待修方案。**
