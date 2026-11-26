# Hypnostasis Coop

把原版 Hypnostasis 适配为 **2–4 人合作一周目**的开发工程。使用原游戏场景、剧情、敌人和物品系统，房主裁决共享世界；个人装备、阅读、物品消耗和队伍存档有各自的协议。以中文端体验为当前目标。

**当前双机测试候选面向游戏 build 26923420。** 两端先使用 `playtest/26923420-two-pc` 的同一提交构建，按安装文档测试 Steam 好友房间。此次本机双人从正式版新档推进到社区心锁后，双方读完预言并共同存档。下水道 B  C 和后期结局另有双人验收记录。两台独立电脑间的首次实连仍待验证。[双机步骤](docs/INSTALL.md#两台电脑首次联机)  [逐阶段进度](docs/联机进度.md)

## 新成员从这里开始

| 要了解什么 | 阅读入口 |
| --- | --- |
| 从开局到结局，每个阶段测到哪了？ | [联机主线分阶段进度](docs/联机进度.md) |
| 要接着开发，具体哪一步失败、怎样算修好？ | [技术路线图与验收记录](docs/status-roadmap.md) |
| 全项目技术选择、多人体验原则及长期推进顺序 | [设计与技术路线](docs/design-principles.md) |
| 联机架构、权威、事务、AI、存档、屏障和源码入口 | [架构](docs/architecture.md) |
| 原游戏区域、真实路线、关键物品和适配边界 | [游戏与地图手册](docs/game/README.md) |
| 安装、本地构建、中文启动、卸载和 Steam 更新处理 | [安装与构建](docs/INSTALL.md) |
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

- `patch/`：本候选的 144 项产品覆盖文件，`res://` 布局；它不是原游戏完整 Godot 工程。
- `tools/`、`installer/windows/`：Python 开发构建和 Windows 本地安装器源码。
- `tests/`：私有驱动、79 个历史案例模板、源码审查模板、历史结果及 7 项最新结果。历史数量不是已通过数量。
- `docs/`：设计决策、原游戏结构、协作路线、验收边界；`metadata/`：原资源位置/校验值和源码指纹。
- `proposals/`：未批准、未合入的差异档案，不由产品构建加载。

`main` 是当前 143 源候选；`archive/installed-26871657` 归档较早的已安装 99 源版本；`handoff/26898169-pre-fix` 固定本次交接点。旧版本的验证不能自动用于当前版本。

仓库不包含原 EXE、PCK、DLL、资产全集、密钥或个人整档。资源索引只是路径/偏移/哈希，不是资源本体；原内容由本机构建工具从合法安装只读获取。源码来源和使用边界见 [PROVENANCE.md](docs/PROVENANCE.md)。这是私有协作仓库，成员需要仓库访问权限。
