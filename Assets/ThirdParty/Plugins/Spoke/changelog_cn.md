# 更新日志

## 1.2.2 - 2025-12-27

更新列表：

- 用 `UnitySignals` 取代 `SpokeTeardown` 处理 Unity 生命周期事件。
- `Reaction` 现使用 `AutoArmTickAfterInit`，以获得更干净的初始化。

## 1.2.1 - 2025-09-11

本次发布带来一些小调整和性能提升。

更新列表：

- 在 `Spoke.Runtime` 中实现了最小堆，性能有明显提升。
- 调整了嵌套树刷新语义：创建树的作用域在栈上时，该树会获得优先级提升。它可在此窗口内多次进行嵌套刷新，而不是一次性的急切刷新。
- 调整 `SpokeSingleton`，使其 Init 方法为抽象而非虚方法。

## 1.2.0 - 2025-09-04

这才是真正的 v1.0。我对 `Spoke.Runtime` 的现状很满意，预计不会再做大的结构调整。

如果通过 `SpokeBehaviour` 使用，`Spoke.Reactive` 不受影响。`FlushEngine` 已被移除，其能力整合进了 `SpokeTree`。

更新列表：

- `Spoke.Runtime` 模块中的 `SpokeTree` 成为树的根调度器。它可以被运行时自动刷新（接替 `FlushEngine`），也可以由用户增量式 tick。
- 重写了所有文档，包括 `Spoke.Reactive` 与 `Spoke.Runtime`。
- 拆分代码到独立文件并添加注释，提升可读性与理解度。
- 为 `SpokeRuntime` 添加了无限循环防护。

## 1.1.3 - 2025-08-20

`Spoke.Runtime` 发生了许多重大变化，虽然 `Spoke.Reactive` 的 API 保持不变。本次发布加入了更好的日志、虚拟 Spoke 调用栈，以及自省能力。上一版的全局 flush 引擎被移除。我找到了让嵌套 flush 既安全又可预测的方法。

在 Unity 语境下，嵌套 flush 非常有用。如果一个 `SpokeBehaviour` 在 flush 时实例化了另一个行为，新行为应当立即 flush 来初始化。因此本次发布加入了允许嵌套 flush 的规则：

- 树按优先级层分组，高优先级可嵌套在低优先级中。层级由调用 `SpokeRuntime.SpawnTree` 或 `SpokeRuntime.SpawnEagerTree` 决定。
- 当一个 `SpokeTree` 在另一个 flush 过程中被创建时，若其优先级层不低于当前层，可在该 flush 内嵌套刷新一次。
- 其他情形下，树会被延迟，并按创建顺序刷新；每棵树在创建时会分配一个时间戳。

这些规则确保嵌套 flush 的决策单向且严格：如果 A 可嵌套于 B，则 B 不可嵌套于 A。

更新列表：

- `SpokeRuntime` 作为 Spoke 树的全局协调器。它是一个静态类，提供生成树与批处理更新的能力。
- 在 `SpokeRuntime` 中实现并暴露了虚拟栈。Spoke 在 epoch 初始化与 tick 时产生栈帧。
- 改进的日志会以树形输出虚拟栈，便于观察跨树结构的执行流。
- `SpokeIntrospect` 提供遍历 epoch 树的函数，可用于可视化。
- `FlushLogger` 被移除，改为在错误日志中显示 Spoke 栈。
- `SpokeException` 会沿 Spoke 树向上传播，并附带故障点的 Spoke 栈快照。
- 移除 `FlushEngine.Batch`（现由 SpokeRuntime 提供）、`FlushEngine.Global` 与 `FlushEngine.AddFlushRegion`。

## 1.1.2 - 2025-08-14

本次更新聚焦 `FlushEngine`（原 SpokeEngine），以及选择全局引擎或每个行为独立引擎的策略。过去每个 `SpokeBehaviour` 拥有自己的 `FlushEngine`，可能导致一个引擎在 flush 时触发另一个引擎的嵌套 flush。虽强大但有风险。现在默认是单一全局 `FlushEngine` 作为所有 `SpokeBehaviour` 的根，仅允许一个引擎同时 flush。

仍可通过 `SpokeRoot.Create(new FlushEngine(...))` 创建独立树以实现嵌套 flush，但这已是高级的主动选择。

另一重要变化是 `s.Export` 与 `s.Import`，示例：

```cs
s.Effect(s => {
    s.Export(new SomeResource());
    s.Effect(s => {
        var resource = s.Import<SomeResource>();
    });
});
```

导出的对象对同一词法作用域可见，所有子代与后续同级均可导入。

更新列表：

- `SpokeEngine` 重命名为 `FlushEngine`，而基类 `ExecutionEngine` 改名为 `SpokeEngine`
- `FlushEngine.Batch()` 变为静态方法，阻止所有引擎 flush，取代原先的逐引擎批处理
- `FlushEngine.Global` 成为所有 `SpokeBehaviour` 绑定的单一引擎，意味着同一时间仅有一个 `SpokeBehaviour` flush
- `FlushEngine.AddFlushRegion` 便捷地在一个引擎下挂载嵌套 `FlushEngine`，`SpokeBehaviour` 正在使用这一机制
- `s.Export` 与 `s.Import` 取代 `TryGetLexical` 与 `TryGetContext`
- 正确处理在执行中自行释放根节点或从 dock 中移除自身的 Epoch
- 将所有 `Call`、`OnCleanup` 与 `Use` 资源按声明逆序正确释放，并汇总在一个数组中

## 1.1.1 - 2025-08-04

该更新继续打磨 `Spoke.Runtime` 中的声明式生命周期树。Spoke 及其响应式引擎的文档化行为未变。Reactivity API 正在趋于稳定，即便运行时仍在频繁调整。

最终，运行时将成为 Spoke 的关键抽象，而 Reactivity 将是其上的一个可能模块。

关键变化：

- 实现了 `PackedTreeCoords` 以高效排序执行顺序
- 将 `Dock` 从 `Spoke.Reactive` 移至 `Spoke.Runtime`，它是 epoch 模型的核心原语
- 将 `EffectBuilder` 等构建器改为 struct 而非 class
- 为 `EffectBuilder.Subscribe` 添加了 `UnityEvent` 重载
- 移除 `Spoke.Runtime` 中的 Node，由 Epoch 直接管理树结构
- 采用函数式组合风格配置 Epoch 与 ExecutionEngine，替代抽象生命周期方法
- 移除 Epoch.GetSubEpochs。出于安全考虑，Epoch 只能向上查看，不能向下探查；需显式向上提供内部状态，无法向树下方窥探

## 1.1.0 - 2025-07-14

一次包含多处破坏性变更的大更新，抱歉影响到尝试 Spoke 的朋友们！主要是外部 API 的命名调整，更大的改动在内部。

我在游戏项目中发现两块与 Spoke 形态类似的代码：

- 一个关注 CPU 预算的协程式系统（纯函数实现，无 IEnumerator）。
- 一个为关卡生成任务、基地、敌人与奖励的程序化生成系统。

这两个问题都涉及创建嵌套生命周期的树，就像 Spoke，且与响应式无关。

我为三者找到了统一的抽象：一个树形执行引擎，实现在 `Spoke.Runtime.cs` 中。响应式代码现位于 `Spoke.Reactive.cs`，构建在该运行时之上。响应式行为与此前相同，仅有命名变化。关键区别在于心智模型已固化：全面转向声明式生命周期树，不再有 Memos 的独立 flush 阶段。

主要变化：

- 新增文件 `Spoke.Runtime.cs`，实现用于未来模块实验的基础抽象
- 将 `Spoke.cs` 更名为 `Spoke.Reactive.cs`，并以运行时为基础重构
- 移除 DSL 中所有 "Use" 前缀，`s.UseEffect()` 现为 `s.Effect()`；之前的 "Use" 语义已不再适用
- 移除 Memos 的独立 flush 阶段；现在它们与 effects 一样按命令式顺序 flush
- 添加 `Effect<T>`，类似 Memo，但可嵌套，而 Memo 不可
- 添加 `Epoch` 作为生命周期树中所有对象的基类
- 添加动态词法作用域：effects 可在更年轻的同级中找到上下文对象，而不仅是祖先，类似编程语言的词法作用域

## 1.0.1 - 2025-06-26

- 将所有 id 改用 `long` 而非 `int`
- 为 `EffectBuilder` 添加 `CreateContext` 与 `GetContext`
- 跳过执行祖先已计划重挂载的 Memo
- 修复 `SpokeSingleton` 在场景卸载时未正确清理的问题

## 1.0.0 - 2025-05-17

- 初始公开发布
- 核心响应式引擎（`Spoke.cs`）
- Unity 集成（`Spoke.Unity.cs`）
- 示例用法与文档
