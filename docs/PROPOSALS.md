# 未应用的历史修复提案

这里保存曾经写出、后来隔离的三项修复差异，供接手者了解思路和审查。**它们未获准应用到当前产品，尚未完成构建或实机验收，不是已解决问题，也不是可直接覆盖的新版补丁。** 当前产品仍是 143 源；不要用旧 144 源暂存树替换它。

本次归档只比较当前 143 源与隔离的 144 源快照，没有修改产品、运行游戏、构建或执行 `git apply`。两份快照的净差异只有 **新增 1 文件、修改 2 文件**，其余 141 个已有文件一致。每项 manifest 保存历史输入、历史实际整合前的祖先、当前基线、隔离结果及 diff 的 SHA256。

总清单见 [proposals/manifest.json](../proposals/manifest.json)。它的状态 `ARCHIVE_ONLY_UNAPPLIED_UNAPPROVED_UNVALIDATED` 和 `apply_ready: false` 是有意设置；哈希吻合只证明来源，不能代替批准或验收。

## 三项提案

| 归档 | 当前基线的净差异 | 原因与边界 | 现状 |
| --- | --- | --- | --- |
| [water-lifecycle-source-r1](../proposals/water-lifecycle-source-r1/manifest.json) | 新增 `patch/scripts/water.gd` 覆盖 | 在原毒水 tick 中检查实际玩家有效、在树内、属于当前世界，再做原碰撞/伤害；原伤害数值与间隔不变。针对读档拆卸期间空 body 警告的源码候选，不是已确认红药崩溃的修复。 | 原始覆写草案归档；未应用、未批准、未验收。 |
| [venue-edge-source-r2](../proposals/venue-edge-source-r2/manifest.json) | 仅修改 `patch/scripts/mp/world/venue_wrath_mp.gd` | 将实际 library 场景补入现有 Wrath 原 emit 转交范围。当前 143 源已经包含旧包其余适配，不应重放旧整包。 | 提取出的单文件差异与历史实际祖先匹配；旧整包的独立 Injector 输入过期，禁止整包覆盖。 |
| [root-rpc-registration-r1](../proposals/root-rpc-registration-r1/manifest.json) | 修改 `patch/scripts/mp/session/mp_session.gd` | 在连接前创建 Valve/DarkAltar 固定根 RPC 端点；来源绑定、欢迎和代次检查仍由原服务负责。 | 当前字节哈希与历史实际祖先一致；这不是快慢端/重连已通过的声明。 |

具体差异：[Water](../proposals/water-lifecycle-source-r1/changes.diff)、[Wrath](../proposals/venue-edge-source-r2/changes.diff)、[根 RPC 注册](../proposals/root-rpc-registration-r1/changes.diff)。

## Water 的两个不同祖先

当前 `patch/` 内没有 `water.gd`，所以仓库差异表现为从 `/dev/null` 新增一份覆写脚本；manifest 的 `current_143_sha256` 和 `historical_import_ancestor_sha256` 均为 `null`，不能将它解释为丢失来源。

它另有原游戏构建 `26898169` 的脚本资源祖先。manifest 单列原 bytecode 和还原脚本哈希，[original-resource-review.diff](../proposals/water-lifecycle-source-r1/original-resource-review.diff) 只展示相对该原脚本的修改，便于审查实际新增内容。**这份 review diff 不是针对当前仓库可直接应用的补丁**；原游戏二进制与资产不在本归档内。

## 为什么不能重放旧 venue 整包

历史 `venue-edge-source-r2` 清单有 6 个文件，但当前与隔离快照之间只有 Wrath 一处不同。其余文件在 manifest 的 `omitted_historical_bundle_files` 中列明：当前已有的文件标为 `ALREADY_PRESENT_IN_CURRENT_143`；独立 Injector 输入的哈希与当前合并后的 Injector 不同，标为 **`OBSOLETE_STANDALONE_OVERLAY_INPUT`**。

这是旧三方整合输入与当前综合文件的差异，不代表应该用旧 Injector 覆盖当前文件。归档只保存已经核实的净差异，没有把旧完整源码包伪装成可应用版本。日后当前文件发生改变，即便这里的单文件 diff 文字还能套用，也必须重新比较祖先；不得自动当作兼容。

## 接续时的检查

1. 先核对[当前状态与路线图](status-roadmap.md)和用户授权。共享仓库、创建分支或文档归档不自动授权产品修复。
2. 对照 manifest 的当前文件哈希。哈希不符时标记为过期/需重审，不擅自把本归档的目标文件当作最新版本。
3. 获得修复批准后，按每项已确认问题和现有代码重新审查最小改动；保留正常消费、恢复及原玩法条件。不要把红药空 multiplayer 崩溃与 Water 警告混成一个修复。
4. 验证分别覆盖真实原案例：Water 的整档拆卸与正常毒水行为；library 客机触发后房主生成与去重；根服务快慢载入/重入的 RPC 路径和原握手。未经这些验证，不将状态改成已解决。

所有 diff 采用 LF 文本表示；源码 SHA256 记录的是归档时原始文件字节。因此换行标准化后的应用结果不应未经核对就声称与目标字节哈希相同。本归档没有执行应用兼容性测试。
