# Hypnostasis Coop

把原版 Hypnostasis 适配为 **2–4 人合作一周目**的开发工程。使用原游戏场景、剧情、敌人和物品系统，房主裁决共享世界；个人装备、阅读、物品消耗和队伍存档有各自的协议。以中文端体验为当前目标。

**当前是开发候选，不是已经完整通关验收的朋友开玩版。** 主线连续证据停在下水道 `sewer2a lowerB`；后期有大量独立机制验证，不能相加称为全流程完成。最新七项实机测试 **3 项范围内通过、4 项受阻**。旧版发现的红药转场崩溃、献祭合法存档恢复问题已在 26923420 修复，并通过[四端红药和双端献祭验证](metadata/p0-26923420.json)。26923420 分支已通过本机双人正常开局、教程共同存档、双方退出和重启后的整队恢复。详见[本次验证](metadata/checkpoint-26923420.json)。

## 新成员从这里开始

| 要了解什么 | 阅读入口 |
| --- | --- |
| 已完成、失败、未测、下一步和验收条件 | [状态与路线图](docs/status-roadmap.md) |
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
git clone https://github.com/Rivelloon/hypnostasis-coop.git
cd hypnostasis-coop
python tools/check_repo.py
python -m unittest discover -s tests/tools -p test_tooling.py
```

前两项验证不启动游戏。按 [安装文档](docs/INSTALL.md) 从自己游戏在 `.local/` 构建独立运行目录；原安装不被覆盖。测试默认只输出计划，暂停状态由 `tests/launch_policy.json` 约束。

## 仓库内容与版本

- `patch/`：143 项产品覆盖源码，`res://` 布局；它不是原游戏完整 Godot 工程。
- `tools/`、`installer/windows/`：Python 开发构建和 Windows 本地安装器源码。
- `tests/`：私有驱动、79 个历史案例模板、源码审查模板、历史结果及 7 项最新结果。历史数量不是已通过数量。
- `docs/`：设计决策、原游戏结构、协作路线、验收边界；`metadata/`：原资源位置/校验值和源码指纹。
- `proposals/`：未批准、未合入的差异档案，不由产品构建加载。

`main` 是当前 143 源候选；`archive/installed-26871657` 归档较早的已安装 99 源版本；`handoff/26898169-pre-fix` 固定本次交接点。旧版本的验证不能自动用于当前版本。

仓库不包含原 EXE、PCK、DLL、资产全集、密钥或个人整档。资源索引只是路径/偏移/哈希，不是资源本体；原内容由本机构建工具从合法安装只读获取。源码来源和使用边界见 [PROVENANCE.md](docs/PROVENANCE.md)。这是私有协作仓库，成员需要仓库访问权限。
