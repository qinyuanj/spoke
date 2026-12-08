# 宿主集成最佳实践

范式决策见 `docs/adr/0004-auto-first-integration-paradigm.md`。

本仓库作为纯 Lua 5.4 库不附带可运行 `examples/`；消费方项目按本文模式在自己的宿主侧装配（ADR 0007、ADR 0014）。

## 范式

- **默认使用 Auto 树**（`SpokeTree.spawn`）。宿主事件回调里修改状态后，`SpokeRuntime` 在当前调用栈内同步排空，视图更新在回调返回前完成，与上游 C# 实战一致。
- **Manual 树保留给三个场景**：高频写入合并（拖拽或动画在一帧内多次写同一状态只渲染一次）、大计算分帧（`tree:tick()` 逐步推进）、调试单步。

Manual 树的驱动节拍由宿主侧提供。在宿主每帧或定时器回调里推进：

```lua
-- 在宿主的帧更新或定时回调中调用：
local function on_frame(_dt)
	tree:flush()
end
```

## 树的组织

- **多棵小树**。为每个 UI 面板、实体或管理器各建一棵 Auto 树，不要把整个应用塞进一棵全局大树。
- **跨树共享状态**。把共享 `State` / `Trigger` 放在模块表里，或在挂载时通过 `SpokeTree.spawn(name, root, services)` 注入，树内再用 `s:import` 读取。`s:export` 与 `s:import` 只沿单棵树内部的父链解析，不能跨树查找。
- **组合根用 `Effect`**。`effect`、`memo`、`phase`、`dock` 这些组合方法只在 `EffectBuilder` 上（`Epoch` builder 没有），因此树根通常是一个不读信号的 `Effect`，块只在挂载时跑一次并搭建子结构。

## 常见用法

- **捕获 `Dock`**。在挂载窗口内将 `local dock = s:dock(...)` 存入 upvalue，宿主事件在窗口外调用 `dock:call(id, epoch)` 或 `dock:drop(id)`。builder 在窗口外会密封，`Dock` 不会。Dock 键必须是非空字符串，应使用稳定的业务 ID。
- **结构事件与值变化**。增删成员这类结构变化不改变单个 `State` 的值时，用静态 `Trigger`（`s:effect(block, { roster_changed })`）；值变化用 `s:d(signal)`。
- **一次事件写多个状态**。用门面 `require("spoke")` 导出的 `spoke.batch(fn)` 合并成一次 flush，避免同时依赖多个状态的 `Effect` 重复执行。

## 生命周期

- **Auto 树 spawn 即挂载**。`SpokeTree.spawn` 返回时初始执行已同步完成，无需额外动作。
- **Manual 树 spawn 后补一次 `tree:flush()`**。`spawn_manual` 只同步运行 root `Init`，`Effect` 块等待首个 Tick；不先 flush 一次，早于首帧的事件会碰到尚未挂载的 `Dock`。
- **宿主对象销毁时显式调用 `tree:dispose()`**。核心库不绑定任何宿主生命周期钩子；当面板关闭、实体销毁或场景退出时调用 `tree:dispose()`，逆序清理整棵子树。

## 错误边界

核心内置三层错误边界：Epoch 包装为 `SpokeException`、`SpokeTree` 置 faulted 并停止当前 flush、`SpokeRuntime` 通过 `xpcall` 兜底记录日志且不向上抛出（ADR 0002）。宿主事件回调无需再包 `pcall`；故障可从 `tree.fault` 读取，自定义日志可替换 `SpokeError.log` 或在 `services` 中注入 `logger`。
