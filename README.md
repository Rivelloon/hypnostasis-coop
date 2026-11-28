# Hypnostasis Coop

2026-11-28 固定新队伍补充：独立多轮搜刮、个人已领标记、暗球待选、搜取死亡队友背包；双人/四人原引擎专项及相关存读通过。[使用规则与边界](docs/game/固定队伍搜刮与尸体取物.md) · [分批验收](metadata/party-loot-26923420.json)。

2026-11-28：第 3 项已切换为独立构筑经济：个人银币/圣甲虫、个人商店资格、逐人流程物资、首次装备全员资格、个人暗球与炼金，符号二级知识共享。已做本机 2–4 人机制及冷读验收；[规则、迁移限制和全部联机按键](docs/game/独立构筑经济收尾.md) · [源码与验收指纹](metadata/independent-economy-26923420.json)。所有队员须更新到同一构建。

**最新真人反馈修复在 `main`。** 处理死亡观看过场、复活视角、共享首次教程、倒地投票换区、教程团灭出口和返回菜单字号；续篇已补旁观切换、只读交互画面、后续介绍和阅读中死亡清理。所有成员须用同一最新 `main` 提交构建更新，旧双机候选分支不自动包含这些修复。[规则与验证边界](docs/game/实测反馈与修复-2026-11-27.md)。

旁观操作及后期介绍的具体规则、存读权限说明见[旁观交互续篇](docs/game/旁观交互与后续介绍-2026-11-27.md)。

房主可在合作大厅设置 **2／3／4 人上限（含房主）**，Steam 和直连同步执行；客机只读，不能缩至当前人数以下。[使用与验证](docs/game/房间人数设置.md)。

把原版 Hypnostasis 适配为 **2–4 人合作一周目**的开发工程。使用原游戏场景、剧情、敌人和物品系统，房主裁决共享世界；个人装备、阅读、物品消耗和队伍存档有各自的协议。以中文端体验为当前目标。

**当前双机测试候选面向游戏 build 26923420。** 两端使用 `playtest/26923420-two-pc` 的同一提交构建，按安装文档测试 Steam 好友房间。玩家与朋友已实测双机联机。各地图、结局和 Boss 的双人测试范围见玩家进度表。[双机步骤](docs/INSTALL.md#两台电脑首次联机) · [玩家进度表](docs/联机进度.md)

当前 `main` 的新增规则：倒地有 60 秒救援窗口；由存活队员在铜绿法阵成功存档，倒地倒计时中和已经死亡的队友都可按各自 50% 最大生命归队并集体保存，不必等待倒计时结束。两端均需使用包含该改动的同一 `main` 构建，旧双机候选分支不自动包含新规则。[死亡与恢复说明](docs/game/死亡救援与队伍恢复.md)

第 6 项已按用户决定收尾：多人禁用以太背包时停，其余以太效果和升级保留；个人精神状态、药效与免疫剩余时间随队伍档恢复，升级不抢队友操作。双人／四人及冷读档验证范围见[能力规则](docs/game/理智幻觉与符文能力.md)和[验收记录](metadata/personal-abilities-26923420.json)。

## 在游戏里和队友说话

进入联机地图后，按 **Y** 打开队伍聊天，**Enter** 发送，**Esc** 取消。Y 已绑定时会依次尝试 T、U，实际按键见进图提示。聊天中可用 PageUp、PageDown 翻历史。房主建房后可在合作大厅的 **多人设置 · 友军伤害** 控制队友武器直击和炸弹误伤。新房间默认关闭。

## 新成员从这里开始

| 要了解什么 | 阅读入口 |
| --- | --- |
| 主线和其他联机功能做了哪些，还缺什么？ | [玩家进度表](docs/联机进度.md) |
| 怪物会追谁、哪些招式会误伤，最终 Boss 测到哪了？ | [敌人与 Boss 清单](docs/game/敌人与Boss攻击判定清单.md) · [最终 Boss 换位实测](docs/game/索敌原图补测.md#最终-boss-的实际扣血) |
| 要接着开发，具体哪一步失败、怎样算修好？ | [AI 验收工作表](docs/联机验收工作表.md) · [历次验收记录](docs/status-roadmap.md) |
| 十项开发工作各做到哪里，下一步验什么？ | [项目总路线与验收条件](docs/design-principles.md#全项目推进路线) |
| 联机架构、权威、事务、AI、存档、屏障和源码入口 | [架构](docs/architecture.md) |
| 原游戏区域、真实路线、关键物品和适配边界 | [游戏与地图手册](docs/game/README.md) |
| 安装、本地构建、中文启动、卸载和 Steam 更新处理 | [安装与构建](docs/INSTALL.md) |
| 按剧情节点、测试用途找存档和槽位 | [存档索引](docs/存档索引.md) |
| 如何写和运行测试，历史证据如何解释 | [测试手册](tests/TESTING.md) · [覆盖范围](tests/COVERAGE.md) |
| 与其他开发者/agent 接续，不重复或互相覆盖 | [协作流程](CONTRIBUTING.md) · [agent 规则](AGENTS.md) |
| 每个产品文件、原资源依赖和冻结身份 | [源码导航](docs/SOURCE_INDEX.md) · [版本清单](metadata/game-version.json) |
| 未应用的修复草案 | [草案说明](docs/PROPOSALS.md) |
| 交接时实际验证了什么 | [交接验证](docs/HANDOFF_VALIDATION.md) |

## 快速开始

Windows x64、Python 3.11+、自己合法安装的游戏 **build 26923420**。Steam 若已经更新到其他字节版本，先做适配审查，不要删除哈希检查。

```powershell
git clone --branch playtest/26923420-two-pc https://github.com/Rivelloon/hypnostasis-coop.git
cd hypnostasis-coop
python tools/check_repo.py --allow-product-changes
python -m unittest discover -s tests/tools -p test_tooling.py
```

前两项验证不启动游戏。按 [安装文档](docs/INSTALL.md) 从自己游戏在 `.local/` 构建独立运行目录；原安装不被覆盖。测试默认只输出计划，暂停状态由 `tests/launch_policy.json` 约束。

## 仓库内容与版本

- `patch/`：当前产品覆盖文件，`res://` 布局；它不是原游戏完整 Godot 工程。
- `tools/`、`installer/windows/`：Python 开发构建和 Windows 本地安装器源码。
- `tests/`：私有驱动、79 个历史案例模板、源码审查模板、历史结果及 7 项最新结果。历史数量不是已通过数量。
- `docs/`：设计决策、原游戏结构、协作路线、验收边界；`metadata/`：原资源位置/校验值和源码指纹。
- `proposals/`：未批准、未合入的差异档案，不由产品构建加载。

`main` 持续合入已验收的功能增量，实际源数和字节以 `tests/launch_policy.json` 为准；`archive/installed-26871657` 归档较早的已安装 99 源版本；`handoff/26898169-pre-fix` 固定本次交接点。旧版本的验证不能自动用于当前版本。

仓库不包含原 EXE、PCK、DLL、资产全集、密钥或个人整档。资源索引只是路径/偏移/哈希，不是资源本体；原内容由本机构建工具从合法安装只读获取。源码来源和使用边界见 [PROVENANCE.md](docs/PROVENANCE.md)。这是私有协作仓库，成员需要仓库访问权限。
