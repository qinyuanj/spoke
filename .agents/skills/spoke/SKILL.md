---
name: spoke
description: 指导本仓 Lua 5.4 Spoke 移植与使用。凡是实现、修改、调试或评审 Epoch/Ticker/SpokeTree/Dock、Trigger/State/Effect/Reaction/Memo/Phase，移植上游 C# 行为，编写相关 busted 测试，或把 spoke 接入蛋仔 UGC，都应使用本技能；即使用户只提到生命周期、调度顺序、cleanup、tree coordinates、动态依赖、batch、Auto/Manual flush 或宿主集成问题，也应加载。
---

# Spoke（Lua 5.4）开发

## 核心原则

“忠实移植”指保留可观察语义：生命周期、清理与调度顺序、批处理、重入、故障边界、依赖跟踪及边界情形。不要把 C# 的泛型、重载、命名或集成方式当作必须复制的表面形式。

按以下优先级解决依据冲突：

1. 当前源码与其 busted specs 说明本仓现在实际做什么。
2. `docs/spec.md` 是验收契约；`CONTEXT.md` 统一术语；现行 ADR 记录本仓有意偏离。
3. 上游文档、源码与测试解释设计意图和待移植行为。

本仓契约与上游不同，按本仓契约开发。任务要求改变契约时，同步更新规格或 ADR，不把偏差异化为无声的代码行为。

活契约和时点记录要分开对待。`docs/spec.md`、`CONTEXT.md`、`docs/adr/` 描述本仓现在**必须**成立的规则，契约变化时同步更新；`docs/test-porting-audit.md` 和 `docs/research/` 是某个时点留下来的台账，回答“上游哪些测试有对应物、当时怎么判断的”。改了代码就顺手刷新台账里的 `N successes` 数字，会把一份历史记录变成第二份易腐的规格——台账只在它的结论本身被推翻时才需要改。

## 工作流

### 1. 界定行为契约

先读与本任务相关的 `docs/spec.md` 小节、目标模块和镜像 spec，再看上游对应材料。列出需要保持或新增的可观察行为，尤其是顺序、重入、清理和错误路径。移植任务要找到上游测试 oracle，而不是只按 README 推测。

完成标准：能用简短清单说明目标行为、涉及的公共面、需要新增的边界测试，以及是否存在有意的上游差异。

### 2. 只加载当前分支需要的参考

| 任务分支 | 阅读 |
| --- | --- |
| Epoch、Ticker、Tree、Dock、坐标、调度或故障 | `references/runtime.md` |
| Trigger、State、Computation、Effect、Reaction、Memo、Phase | `references/reactive.md` |
| 从上游 C# 移植功能或测试、核对差异 | `references/upstream-porting.md`（先在本仓台账取证，必要时再读上游原文） |
| 蛋仔宿主、EUI、部署、Auto/Manual 选择 | `references/eggy-integration.md` |
| 测试组织、验证与质量门禁 | `references/testing.md` |

涉及跨层行为时读全相关分支。例如 Effect 重跑同时涉及 Reactive 依赖和 Runtime attachment rollback。

### 3. 先用测试钉住行为

在 `tests/` 的镜像路径添加或修改 `*_spec.lua`。优先断言外部可观察结果：回调日志、Tick 次数、订阅通知、清理顺序、fault 状态和协调顺序。只有测试对象本身就是内部模块契约时，才直接检查内部状态。

修复 bug 时，让回归测试先复现问题；移植功能时，覆盖上游正常路径和最刁钻的边界路径。新写的用例要在实现到位前亲眼看到它失败——临时撤掉实现或先把断言写反——否则你无法区分“测到了”和“恰好通过”，交付时就只剩一句没有分量的“测试通过”。异步宿主代码不能用普通 builder 偷渡 attachment，应测试 capturable ports 或 Dock 的正确所有权。

### 4. 做最小且完整的实现

遵循现有模块边界和 Lua 约定：模块返回一张表，文件与方法使用 `snake_case`，类型表使用领域术语的 PascalCase，实例方法用 `:` 调用。公共入门面通过 `common.packages.spoke.api` 暴露；高级运行时能力可以 deep require。

本仓只分发库。消费方集成代码属于消费方项目：不要在 `common/packages/` 下新建一个业务包冒充库的一部分，也不要恢复 `examples/`（ADR 0007）。任务确实要求在本仓演示集成时，把代码放在包树之外、标明它不是分发内容，并让核心包保持零宿主依赖；只有这处放置本身会成为长期决定时，才值得写 ADR。

核心库保持纯 Lua 5.4，不读取蛋仔全局、不注册宿主计时器。性能优化先取得行为正确的实现和回归测试；没有具体需求时不引入对象池。

### 5. 验证并闭合契约

先跑相关 spec 以快速定位，再从仓库根运行完整 `busted`。完成标准是完整套件报告 `0 failures / 0 errors`，新增边界行为有测试，且公共契约变化已反映到规格、术语或 ADR。无法运行测试时明确报告，不能把代码审查当作测试通过。

高风险调度、坐标和反应式变更按 `references/testing.md` 决定是否补覆盖率与 viewer 质量门禁。

## 快速语义检查

- Init 同步执行；普通 Epoch 首个 Tick 自动排队。Init attachments 存活整个 Epoch，Tick attachments 在下一次 Tick 前逆序回滚。
- builder 只在回调窗口内有效；跨窗口调度使用 `s:ports()`，动态 keyed 子树使用捕获的 Dock。
- Ticker 按当前 tree coordinate 取最小 pending Epoch。坐标高位比较用 `math.ult`，超过 packed 容量仍要走 parent-chain fallback。
- Auto 树同步 inline flush；Manual 树由调用方 `tick()` / `flush()`。该区别是语义，不是宿主性能开关。
- Trigger 使用 dispatch 起始快照、FIFO 重入队列和逐订阅者错误隔离；State 默认以 `==` 抑制相同值通知。`SpokeRuntime.batch` 只延迟 Auto 树 flush，普通 State subscriber 仍逐次收到每次写入。
- 动态依赖按读取槽位换绑，过期槽位回调要抑制；Effect 先清理再重跑，Reaction 跳过首次运行，Memo 保持纯派生，Phase 只在条件为真时挂载块。
- 用户 Init/Tick 错误进入 fault 传播；cleanup、dispose、Trigger subscriber 与 logger 错误按本仓契约隔离，不能中止后续清理或通知。

## 交付说明

说明改了哪些行为、添加了哪些回归场景、完整测试的实际结果，以及任何有意的上游差异。没能核实的结论写明“未核对”，不要用“上游大概是这样”补空。
