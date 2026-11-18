---
name: spoke
description: 指导本仓 Lua 5.4 Spoke 开发与使用。凡是实现、修改、调试或评审 Epoch/Ticker/SpokeTree/Dock、Trigger/State/Effect/Reaction/Memo/Phase，编写相关 busted 测试，或把 spoke 接入蛋仔 UGC，都应使用本技能；即使用户只提到生命周期、调度顺序、cleanup、tree coordinates、动态依赖、batch、Auto/Manual flush 或宿主集成问题，也应加载。
---

# Spoke（Lua 5.4）开发

## 核心原则

开发时优先保留可观察语义：生命周期、清理与调度顺序、批处理、重入、故障边界、依赖跟踪及边界情形。公共 API 的命名和模块组织遵循本仓 Lua 约定，语义判断落实到可观察行为。

按以下优先级解决依据冲突：

1. 当前源码与其 busted specs 说明本仓现在实际做什么。
2. `docs/spec.md` 是验收契约；`CONTEXT.md` 统一术语；现行 ADR 记录本仓有意偏离。
3. 本技能参考汇总语义与测试边界；与前两项冲突时以前两项为准。

本仓实现与验收契约不同，按本仓契约开发。任务要求改变契约时，同步更新规格或 ADR，不把偏差异化为无声的代码行为。

活契约和时点记录要分开对待。`docs/spec.md`、`CONTEXT.md`、`docs/adr/` 描述本仓现在**必须**成立的规则，契约变化时同步更新；`docs/research/` 等时点记录只用于理解决策背景，只有结论仍成立时才可作为证据，也只有结论被推翻时才需要更新。

## 工作流

### 1. 只加载当前分支需要的参考

| 任务分支 | 阅读 |
| --- | --- |
| Epoch、Ticker、Tree、Dock、坐标、调度或故障 | `references/runtime.md` |
| Trigger、State、Computation、Effect、Reaction、Memo、Phase | `references/reactive.md` |
| 蛋仔宿主、EUI、部署、Auto/Manual 选择 | `references/eggy-integration.md` |
| 测试组织、验证与质量门禁 | `references/testing.md` |

涉及跨层行为时读全相关分支。例如 Effect 重跑同时涉及 Reactive 依赖和 Runtime attachment rollback。

完成标准：每个任务分支对应的参考都已加载，跨层行为涉及的所有分支均已覆盖。

### 2. 界定行为契约

先读与本任务相关的 `docs/spec.md` 小节、目标模块和镜像 spec。列出需要保持或新增的可观察行为，尤其是顺序、重入、清理和错误路径。需要行为 oracle 时，从现有 specs 和本技能参考中的测试重点确定正常路径与边界路径，不只按 README 推测。

完成标准：能用简短清单说明目标行为、涉及的公共面、需要新增的边界测试，以及是否存在有意的契约差异。

### 3. 先用测试钉住行为

在 `tests/` 的镜像路径添加或修改 `*_spec.lua`。优先断言外部可观察结果：回调日志、Tick 次数、订阅通知、清理顺序、fault 状态和协调顺序。只有测试对象本身就是内部模块契约时，才直接检查内部状态。

修复 bug 时，让回归测试先复现问题；新增功能时，覆盖正常路径和最刁钻的边界路径。新写的用例要在实现到位前亲眼看到它失败——临时撤掉实现或先把断言写反——否则你无法区分“测到了”和“恰好通过”，交付时就只剩一句没有分量的“测试通过”。异步宿主代码不能用普通 builder 偷渡 attachment，应测试 capturable ports 或 Dock 的正确所有权。

### 4. 做最小且完整的实现

遵循现有模块边界和 Lua 约定：模块返回一张表，文件与方法使用 `snake_case`，类型表使用领域术语的 PascalCase，实例方法用 `:` 调用。公共门面通过 `common.packages.spoke.api` 暴露；高级运行时能力可以 deep require。

本仓只分发库。消费方集成代码属于消费方项目：不要在 `common/packages/` 下新建一个业务包冒充库的一部分，也不要恢复 `examples/`（ADR 0007）。任务确实要求在本仓演示集成时，把代码放在包树之外、标明它不是分发内容，并让核心包保持零宿主依赖；只有这处放置本身会成为长期决定时，才值得写 ADR。

核心库保持纯 Lua 5.4，不读取蛋仔全局、不注册宿主计时器。性能优化先取得行为正确的实现和回归测试；没有具体需求时不引入对象池。

完成标准：第 2 步行为清单中的每一项都有对应实现或明确的契约决策，且没有超出任务范围的公共面变化。

### 5. 验证并闭合契约

先跑相关 spec 以快速定位，再从仓库根运行完整 `busted`。完成标准是完整套件报告 `0 failures / 0 errors`，新增边界行为有测试，且公共契约变化已反映到规格、术语或 ADR。无法运行测试时明确报告，不能把代码审查当作测试通过。

需要覆盖率或 viewer 质量门禁时，使用 `references/testing.md` 中的命令与工具。

## 快速语义检查

- Init 同步执行；普通 Epoch 首个 Tick 自动排队。Init attachments 存活整个 Epoch，Tick attachments 在下一次 Tick 前逆序回滚。
- builder 只在回调窗口内有效；跨窗口调度使用 `s:ports()`，动态 keyed 子树使用捕获的 Dock。
- Ticker 按当前 tree coordinate 取最小 pending Epoch。坐标高位比较用 `math.ult`，超过 packed 容量仍要走 parent-chain fallback。
- Auto 树同步 inline flush；Manual 树由调用方 `tick()` / `flush()`。该区别是语义，不是宿主性能开关。
- Trigger 使用 dispatch 起始快照、FIFO 重入队列和逐订阅者错误隔离；State 默认以 `==` 抑制相同值通知。`SpokeRuntime.batch` 只延迟 Auto 树 flush，普通 State subscriber 仍逐次收到每次写入。
- 动态依赖按读取槽位换绑，过期槽位回调要抑制；Effect 先清理再重跑，Reaction 跳过首次运行，Memo 保持纯派生，Phase 只在条件为真时挂载块。
- 用户 Init/Tick 错误进入 fault 传播；cleanup、dispose、Trigger subscriber 与 logger 错误按本仓契约隔离，不能中止后续清理或通知。

## 交付说明

说明改了哪些行为、添加了哪些回归场景、完整测试的实际结果，以及任何有意的契约差异。没能核实的结论写明“未核对”，不要用推测补空。
