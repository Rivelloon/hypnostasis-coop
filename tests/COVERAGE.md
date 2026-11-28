# 已完成范围与下一步

2026-11-28 [敌人压力 E 验收](../metadata/enemy-pressure-26923420.json)：最终同包八组通过（源码加载、2／3／4 人地图、2／3／4 人 Boss、迟到入场）。九张候选地图和六组原 Boss 场景；包含新增怪死亡、无资源请求和整队两次读档。冻结战斗/局部定位，不评价真人难度。原小丑/古董箱在快速切图时的 RPC 诊断另列待复现，未以通过断言掩盖。


2026-11-28 固定新队伍补充：[party-loot 验收](../metadata/party-loot-26923420.json)。D 双人独立搜刮/标记存读；E 暗球补选、双人死亡房主/四人竞争搜尸与原红药任务转手、装备弹匣配件/满包恢复、铜绿存读复活，259 脚本加载。D→E 仅 ItemGifts 变化，有定向双人/四人复验。全部为声明夹具的本机原引擎用例，不是自然通关或跨网。

2026-11-28 独立构筑经济收尾新增 12 份分层证据（含两次脚本加载、八组 G 功能、H 四端冷读、I 来源回归）。不是最后一包全用例重跑；H/I 产品一致，G→H 两项来源改动有定向复验。见 [验收清单](../metadata/independent-economy-26923420.json) 与 [规则/用例范围](../docs/game/独立构筑经济收尾.md)。

2026-11-27 新死亡规则的当前验收见[法阵复活增量](../metadata/altar-revival-26923420.json)：真实 60 秒倒地、四人个人上限半血、存活客机带死亡房主过门并法阵保存、失败写入及两阶段恢复。下方保留历史迁移范围，不代表当前缺口。

以下结果来自已结束的原实机批次，本次移植没有复测。完整逐项索引见 `history/case_index.json`；最后 7 次的原摘要见 `history/latest_seven_results.json`。所有“通过”均限于该用例声明的夹具范围。

| 最新用例 | 主驱动（`drivers/scripts/coop/`） | 已证实到哪 | 首个失败/尚未验收 | 下一次验收 |
|---|---|---|---|---|
| rope-two-wells-c | rope_escrow_driver.gd | 共享安装、个人取消/确认、上下井、完整存读通过 | 自然取得绳索与自然路线未覆盖 | 接入真实来源存档，再核队伍分离/后续路径 |
| battery-refund-rejoin-b | battery_recovery_driver.gd | 双端初始化、发电机初始状态 | `original/declared operation approach` | 先确认私有靠近条件与真实入口；退款/再次供电/重连均未测到 |
| venue-psyche-c | venue_puzzle_fixture.gd | 四人并发、错序重置、正确解答、未解/已解全档通过 | 自然抵达和瞄准输入未覆盖 | 用真实前置档衔接；保持按钮谜底不变 |
| venue-rings-c | venue_puzzle_fixture.gd | 初始一致性、原接口操作回执 | `host original focus and canonical lease ACK` | 分清原焦点入口与租约 ACK；交接、旋转与未解档恢复未测到 |
| venue-sorrow-b | venue_story_fixture.gd | 原问答、私有阅读拒存、淡出、全档恢复、原门返回通过 | 会场连续通关未覆盖 | 接上主线资格来源及后续队伍状态 |
| venue-chapel-earned-b | venue_story_fixture.gd | 真实 Sorrow 问答、原门跨图、原 8 香、双端资格 | `complete party save`（资格档） | 先查具体存档返回；Trial、10 秒下降、Abyss 出口未测到 |
| alchemy-original-chain-a | alchemy_chain_driver.gd | 原供血扣血、共享材料、金材料竞争、部分存读与安装预算 | `original/declared operation press` | 先核原配方按钮入口；药物产出、归属与完成档尚未测到 |

旧批次的重要边界：

- Library Wrath：客机原 body 进入已发生，主机授权转发缺口已确认；初始 NPC 已显示，不能声称测到了“客机刷怪而主机完全不刷”的视觉差异。产品修复尚待授权。
- 红药：原生崩溃已定位到旧世界脱离后的根服务 poll→旧 NPC→空 MultiplayerAPI.is_server；G 日志覆盖只取证，没有修复。
- Gehenna：拉开夹具来源位置后两次往返通过；原近距来源返回问题仍存在，不可把 spaced PASS 当作消除原问题。
- 香火四端：同香竞争曾验证共享一次；随后无效槽属旧工具问题。最新 F 的 host 断言过、3 guest 超时，整项 FAIL，尚未继续定位。
- Owl：解锁单项通过，后续往返用例在第二次使用前的局部靠近受阻，未完成往返。
- Cave intro 与若干后期机制/结局演出单项通过；它们分别从独立场景或物品夹具开始，没有完成连续主线资格来源。

## 夹具实际做了什么

| 机制族 | 明确的夹具/入口 | 保留的原规则与未覆盖资格 |
|---|---|---|
| wiring/source audit | 独立地图引导或加载脚本 | 只看接线/加载，不看原路线 |
| foundation | 原 tutorial 队伍初始化，测试设备/消耗品流程 | 不证明整章自然资源分配 |
| camera | 指定原队伍档，局部靠近 North2，原 body/输入 | 原镜头链、阅读和存读；输入档不随仓库提供 |
| sewer boundary | 指定队伍档，有限地面/门观察 | observe 不走路；不证明 North2→C 地面断段可走 |
| material red/owl | 地图、库存红药/token、局部位置 | 原交易接口；不证明击败 Vicar、材料/token 自然取得 |
| green/offering | 地图、绿药或 homunculus1/2/3 物品、局部位置 | 原原子扣物/呈现；物品来源未覆盖 |
| rope/battery | 地图、绳/电池、站位；battery 含受控 poll 延迟/断线 | 原安装和个人交互；不是自然拾取，也不证明不确定扣款下断线的所有组合 |
| alchemy | 地图、金/硫/汞库存、站位 | 血来自原血坛真实扣血；药物不是直接发给玩家 |
| incense/psyche/rings | tutorial 后独立原地图，局部碰撞检测站位，原接口 | 原谜底/时间/资源；不是自然探索或鼠标瞄准验收。G psyche/rings 使用原 2.15m 命中距离 |
| Sorrow/Chapel | 首次独立 lounge，然后原问答/原门/真实点香；局部站位 | 不直接写资格；8 香与原 Sorrow 取得资格，Trial 后段因存档失败未执行 |
| library Wrath/abyss2 | 独立地图、碰撞检测站位、真实 body 进入及原按钮 | 原 AI/伤害不改；不要求 Bot 赢战斗，不证明自然战斗平衡 |
| lighthouse/ending | 地图与种子/结局用普通物品夹具 | 原生长/结局演出协议；不证明合法主线结局分支取得 |
| Gehenna | 来源地图/安全头部站位，原 send_player_to_gehenna 与返回 | 不证明自然噩梦触发条件；近距/spaced 是不同场景 |
| cave intro | tutorial 后独立洞穴，安全站位、原阅读与真实触区 | 保留原完整演出，未自然走到洞穴 |

精确 API、节点路径、物品名、激活参数和继承关系见 `driver_catalog.json` 的源码行引用，并以对应 `.gd` 为准。该索引由源码文本提取，不能代替审查；例如“global_position”所在行可能只是采样。不要仅见到单一 token 就推断写入了进度。
