# 蛋仔 SE 宿主集成最佳实践

范式决策见 `docs/adr/0004-auto-first-integration-paradigm.md`。

本仓库作为库不再附带可运行 `examples/`；集成姿势仍按本文使用，消费方项目可以保留自己的
演示代码或从历史分支恢复示例实现（ADR 0007）。

## 范式

- **默认 Auto 树**（`SpokeTree.spawn`）：宿主事件回调里改状态，SpokeRuntime 同步排空，
  EUI 写在回调返回前完成。与上游 C# 实战一致。
- **Manual 树只用于三个保留场景**：高频写入合并（拖拽/进度动画——一帧内多次写同一
  状态只渲染一次）、大计算分帧（`tree:tick()` 逐步推进）、调试单步。

**Manual 树的帧节拍由消费方提供**：SE 下唯一被手册称为"每帧触发一次"的入口是
`RunService.Heartbeat`，回调收 `deltaTime`（秒）——帧率约 30fps 且会波动，按 `deltaTime`
推进，不要按帧数：

```lua
local conn = RunService.Heartbeat:Connect(function(dt)
  tree:flush()
end)
```

## 树的组织

- **多棵小树**：每个 EUI 面板 / 玩法实体 / manager 一棵 Auto 树，不要做全局一棵大树。
- **跨树共享状态**放在共享模块表里，或通过 `SpokeTree.spawn(name, root, services)` /
  `spoke_eggy.behaviour(unit, init, { services = ... })` 在挂载时注入，树内再用 `s:import` 读取。
  `s:export` / `s:import` 只沿单棵树内部的父链解析，不能跨树发现另一棵树的导出。
- **组合根用 Effect**：`effect/memo/phase/dock` 这些组合原语只在 EffectBuilder 上
  （Epoch builder 没有），所以树根通常是一个不读信号的 `Effect`，块只在挂载时跑一次，
  负责搭出子结构。

## 常见姿势

- **Dock 捕获**：挂载窗口内 `local dock = s:dock(...)` 存进 upvalue；宿主事件在窗口外
  `dock:call(id, epoch)` / `dock:drop(id)`。builder 本身在窗口外是密封的，Dock 不是。
  Dock 键必须是非空字符串；SE 客户端 `Unit.Name` 可能返回空串 `""`，不要直接拿 `unit.Name`
  作 Dock 键，改用业务分配的稳定字符串 ID（如 `tostring(role_id)` 或自增句柄串）。
- **结构事件 vs 值变化**：join/leave 这类结构变化不改变任何 State 的值，动态依赖不会
  触发重跑——结构变化走静态 `Trigger`（`s:effect(block, { roster_changed })`），值变化
  走 `s:d(signal)`。
- **一次事件写多个状态**：用 `SpokeRuntime.batch(fn)`（深 require
  `common.packages.spoke.runtime.spoke_runtime`）合并成一次 flush，避免同时依赖多个状态的 effect
  被重跑多次。这是 monopoly `visual_hold` 攒批需求的对应物。

## 生命周期

- **Auto 树 spawn 即挂载**：`SpokeTree.spawn` 返回时初始渲染已同步完成，无需额外动作。
- **Manual 树 spawn 后要补一次 `tree:flush()`**：spawn 只同步跑 root Init，Effect 块等
  首个 Tick；不补的话早于首帧的宿主事件会撞上未挂载的结构（nil dock）。
- **退出/换场景要显式 `tree:dispose()`**：宿主不会替你拆树（上游对应物：
  MonoBehaviour `OnDestroy → Dispose`，场景卸载也要手动通知）。玩法结束、面板销毁时
   dispose 对应的树，detach 会逆序清理整棵子树。

## 错误边界

核心已内置三层错误边界（Epoch fault 包装 → SpokeTree 置 faulted 停 flush →
SpokeRuntime `xpcall` 兜底记日志不 rethrow，见 ADR 0002）。宿主侧**不要**再用 pcall
包 flush/事件回调——fault 会记录在树上（`tree.fault`），换 `SpokeError.log` 可接管日志。
