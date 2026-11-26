# 接手本工程

先读 README → docs/status-roadmap.md → docs/design-principles.md → docs/architecture.md → docs/game/README.md → tests/TESTING.md。实际代码和带版本的证据优先于历史口头估计。

## 当前授权边界

2026-11-26：本分支已获准完成 26923420 本机双人开局、存档及重启恢复，并已验收。独立验收记录见 [checkpoint-26923420.json](metadata/checkpoint-26923420.json)。本分支的源码检查以旧冻结清单和该次获验的三个文件为准。下段为 26898169 交接时的授权记录。

维护者最近批准的是整理并发布协作仓库。实机测试已经停止；用户明确要求先整理测试结果、得到允许后再修问题。**当前不要启动游戏、继续实机测试或修改产品逻辑。** 可以审阅、整理证据、改进文档和不启动引擎的仓库工具验证。以后用户明确恢复或授权修复时，记录范围与日期，更新 tests/launch_policy.json 和状态文档；本条不是要求每次重复询问已获准的操作。

## 不变条件

- 目标为同一团队 2–4 人共同一周目，中文端，保留作者原路线、怪物阶段、弱点、剧情时长和资格。Bot 打不过或不会走路不能作为改玩法、提高火力或伪造剧情旗标的理由。
- 全流程适配优先，真人战斗压力和资源平衡在后。先审依赖和通用失效模式，再批量实现，按风险安排一轮集中测试；修复后只补受影响验证。不要重复测试普通平地移动。
- 共享世界由房主裁决；个人背包、读取进度、装备领取和返回位置按身份保存。奖励不能一概乘人数，消耗品不能一概复制。事务、ACK、去重、断线和整档恢复一起设计。
- 原代码通过真实 res:// 路径与 LevelInjector 接入。改脚本前核实实际节点、继承关系、注册时机；不要另做一套脱离真实场景的原型。
- 当前 patch/ 为测试时的 143 源候选；metadata/production-lock.json 是这个证据基线。不要把历史 99 源或 proposals/ 的未批准草案覆盖进来。
- tests/drivers 与 diagnostics 是私有测试资源，默认产品构建不加载。独立 fixture 的 PASS 不能写成连续主线完成；前置失败之后的检查是未测，不是产品失败。
- 不提交原游戏二进制、资产全集、解包密钥、令牌、个人存档、身份或原始敏感日志。原资源在参与者合法安装本机只读获取。不要对整仓库擅自加 MIT 等许可证。

## 协作和验证

按 CONTRIBUTING.md 认领一个明确范围，在分支提交。高冲突共享文件（bootstrap、LevelInjector、MPSession、MPSaves、QuestConsumption、转场/屏障）先声明负责人；并行工作通过小提交集成，不能各自扩展互不兼容的协议。

交接必须包含：基准 commit、游戏和 patch 指纹、改变的行为、测试实际输入和人数、最先失败的断言、未到达范围、已知日志、下一步。没有测就写没有测。

无游戏静态检查：`python tools/check_repo.py`；测试工具自测：`python -m unittest discover -s tests/tools -p test_tooling.py`。它们不证明 GDScript 编译或游戏通过。构建说明见 docs/INSTALL.md，实机规则见 tests/TESTING.md。

未来获准改产品时保留冻结基线文件；用 `python tools/check_repo.py --allow-product-changes` 做变更分支静态检查，并在 PR 列出与基线的差异。只有实际新证据才可建立新的验收基线，不能改哈希来伪装旧测试覆盖新源码。
