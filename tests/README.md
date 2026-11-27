# 联机测试入口

| 要做什么 | 去哪里 |
| --- | --- |
| 运行当前构建、挑选用例、隔离存档、判断是否通过 | [测试规范与命令](TESTING.md) |
| 找到对应阶段、房主槽位和起始队伍 | [存档索引](../docs/存档索引.md) |
| 查历史用例覆盖了哪些入口 | [历史覆盖](COVERAGE.md) |
| 复核旧版原生日志覆盖与文件来源 | [G 诊断说明](diagnostics/g/README.md) |

当前用例在 `cases/26923420/`。`cases/latest/`、`cases/historical/` 和 `history/` 保留旧构建的复测依据。私有驱动由 [drivers_manifest.json](drivers_manifest.json) 列出，原 FS 诊断源码统一保存在 `diagnostics/g/patch/scripts/filesystem/fs.gd`。构建时按用例显式选择对应输入。

纯工具检查可从仓库根运行 `python -B -m unittest discover -s tests/tools -p test_tooling.py`。历史移植验证的命令、结论和限制见 [tooling_validation.json](tooling_validation.json)。
