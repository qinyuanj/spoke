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

  > **警告：`Reaction` 默认跳过首轮 Tick，纯动态 `s:d` 监听会静默失效。** `Reaction` 挂载时只订阅
  > 静态 trigger，首轮 block 不执行；Manual 树的 `tree:flush()` 也不会强制未 armed 的 `Reaction`
  > 执行。动态订阅只在 block 运行时通过 `s:d` 注册，因此未传静态 trigger、只读动态 `s:d` 的
  > `Reaction` 首轮不执行，也就永远不会注册动态订阅：Auto 树 `spawn` 后 block 执行次数为 0，
  > Manual 树调用任意次 `tree:flush()` 都不执行，之后修改该 State 也不会唤醒它。

  纯动态 `s:d` 副作用监听请使用 `Effect`（见 `spec` §5.5）：Auto 树 `spawn` 即同步首跑，Manual 树
  首次 `tree:flush()` 首跑，后续 `s:d` 信号变更自动触发重跑：

  ```lua
  local spoke = require("common.packages.spoke.api")

  local my_state = spoke.State.new(0)
  local tree = spoke.SpokeTree.spawn(spoke.Effect.new(function(s)
    s:effect(function(es)
      local value = es:d(my_state)
      -- 首跑与每次 value 变化时执行副作用
    end)
  end))
  -- Manual 树改用 SpokeTree.spawn_manual 时，首次 tree:flush() 完成首跑。
  ```

  如果必须用 `Reaction` 建立动态依赖，传入静态 boot `Trigger` 并在挂载后调用 `boot_trigger:invoke()`
  触发首跑（`s:reaction(block, boot_trigger)` 或 `s:reaction(name, block, boot_trigger)`）。触发一次后，
  后续动态依赖的读取与切换由 `s:d` 正常追踪：

  ```lua
  local spoke = require("common.packages.spoke.api")

  local my_state = spoke.State.new(0)
  local boot_trigger = spoke.Trigger.new()
  local tree = spoke.SpokeTree.spawn(spoke.Effect.new(function(s)
    s:reaction(function(rs)
      local value = rs:d(my_state)
      -- boot 触发首跑与后续 value 变化时执行
    end, boot_trigger)
  end))

  boot_trigger:invoke() -- Auto 树在 invoke 内同步完成首跑并注册 s:d。
  -- Manual 树改用 SpokeTree.spawn_manual：先 tree:flush() 挂载根 Effect，再调用
  -- boot_trigger:invoke()，然后在下一次 tree:flush() 完成首跑。
  ```

- **一次事件写多个状态**：用门面 `require("common.packages.spoke.api")` 导出的 `spoke.batch(fn)`
  合并成一次 flush，避免同时依赖多个状态的 effect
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
