# 联机测试交接

本目录是测试源码与历史证据索引，不是可直接安装的游戏，也不是已完成全流程的证明。移植时没有启动游戏或编译 GDScript；随后获准执行了纯 Python 工具自测，9 项通过。当前用户已暂停实机测试，产品修复也未授权；`launch_policy.json` 默认禁止启动。准备仓库不等于恢复测试。

先读 [TESTING.md](TESTING.md) 和 [COVERAGE.md](COVERAGE.md)。接手一次失败时，从 `history/latest_seven_results.json` 或 `history/case_index.json` 找用例，再打开对应 JSON 中的 `driver_resources`、`historical_first_failure`、`next_acceptance`。不要根据“FAIL”直接改产品。

目录：

- `drivers/`：源自 G 冻结包的 23 项有效私有资源；红药和献祭驱动在 26923420 增加了门、两槽和重启恢复的断言；`drivers_manifest.json` 记录 SHA、autoload。继承驱动也包含在内。`drivers/scripts/filesystem/fs.gd` 是保留原字节的未加载历史诊断副本，已从私有资源/autoload 清单排除，仅显式 `diagnostics/g` 覆盖才会生效。产品自带 `campaign_test_driver.gd` 由仓库 `patch/` 提供。
- `cases/latest/`：最后获准进行的 7 项尝试；3 项范围内通过，4 项失败或阻断。
- `cases/historical/`：其他历史尝试模板，包括撤销和未启动用例。不是待运行队列。
- `cases/source-audit.json`：新源码加载模板；实际会启动引擎并编译，必须等测试授权。
- `history/`：历史输入 SHA、结果摘要、驱动版本差异。没有捆绑历史 PCK、游戏、完整日志或存档。
- `external_profiles_manifest.json`：8 组旧队伍 profile 输入的每文件 SHA。输入不随仓库提供；缺失即阻断，不能用改 flags 代替。
- `diagnostics/g/`：5 个可选日志覆盖与祖先校验清单，默认关闭。它们不是产品修复。
- `tools/`：标准库 Python 工具；仅 Windows x64 可运行实机。Python 3.11+。

本地命令示例（路径均由你指定；新产物放仓库忽略的 `.local/`）：

```powershell
# 只查看计划，不启动引擎
python tests/tools/run_case.py --spec tests/cases/latest/venue-psyche-4-26898169-c.json

# 只组合私有 overlay，不编译/不运行
python tests/tools/build_overlay.py --production-patch patch --output .local/overlay-g1

# 在自己的合法安装上构建独立测试包，不修改安装
python tools/build_local.py --game "<你的 hypnostasis.exe>" --index metadata/game-index-26898169.json --patch .local/overlay-g1/patch --runtime .local/runtime-g1
```

**只有明确恢复测试之后**，由负责集成的人更新 `launch_policy.json` 的授权状态，再选择一个用例：

```powershell
python tests/tools/run_case.py --spec tests/cases/latest/venue-psyche-4-26898169-c.json --runtime .local/runtime-g1 --inputs .local/overlay-g1 --output .local/results/psyche-attempt-01 --execute --allow-template
```

所有模板默认禁跑；`--allow-template` 表示选择并审阅模板，不能越过用户暂停。每次新证据目录独立且不可覆盖。可传 `--executable <稳定的已构建引擎路径>`，但它与运行库必须和本次 `build.json` 精确一致；不会自动修改防火墙或接受旧机器的特殊 exe 哈希例外。

工具移植后的 Python 自测 9 项通过：`python -m unittest discover -s tests/tools -p test_tooling.py`。仅检查合成 PCK、路径约束、原字节 autoload 注入、默认计划不写入/不启动进程，以及 `--execute --allow-template` 不能越过暂停；并覆盖真实 manifest+当前 143 项 project 的完整 overlay 组装、错误 autoload 在创建目录前拒绝；不启动游戏。7 个 Python 源文件的语法检查、两个 CLI 帮助入口和一个真实模板的只读计划也通过。记录见 `tooling_validation.json`，不代表原引擎或玩法验证。
