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
  单父节点直接子槽位上限为 **256**（见下节「Dock 捕获：容量与固定分片」）；需要往一个 Dock
  塞数百实体时，按固定分片组合多个子 Dock。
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

### Dock 捕获：容量与固定分片

- **容量边界**：树坐标每层 8bit，`PackedTreeCoords.MAX_INDEX == 255` 指最大有效零基索引是
  `255`（不是 255 个子节点）。每个父节点（含 `Dock`）的前 **256** 个直接子槽位（零基
  `0..255`）打包有效坐标；**第 257 个槽位**（`index == 256`）起 `coords:extend` 返回共享的
  `INVALID` 坐标（`depth == 255`）。只要任一比较对象的 cursor 是 `INVALID`，比较就回退到
  parent 链慢路径（按完整整数 `coord_index`/`tick_index`/`depth` 比较），**排序仍正确、不会
  fault**；但 Ticker 的 pending 堆里只要存在 `INVALID` cursor，整堆都会退化为慢比较路径，
  直到堆排空清空后才恢复快速插入/排序。槽位数 > 255 且至少半数槽位成为可回收墓碑时（或父
  Dock 坐标刷新时），`Dock` 会 compact 并重建活子节点的打包坐标；槽位回落到有效范围后坐标
  恢复有效。溢出判定依据槽位索引而非 `_live_count`（避免墓碑槽位干扰）；普通 Epoch 的
  `s:export`/`s:call` 行为不受影响。
- **溢出一次性告警**：`Dock` 首次追加到零基槽位 `index > 255` 时，用 `logger.log` 输出一次
  `[WARN]` 日志（含 Dock 名称与当前槽位数/活子节点数）。logger 在 `Dock` Init 时通过
  `s:try_import("logger")` 捕获，因此中间层 `s:export("logger", custom)` 覆盖优先于外层服务
  logger；未导入或没有 `log` 方法时回退到 `SpokeError.default_logger.log`。调用均用 `pcall`
  包裹（不用 `logger.error`/`logger.warn`），logger 自身抛错不会 fault 树。本地槽位总数经
  compact 或全部 drop 回落到 `<= 256` 后重新武装，下次再溢出会再告警一次。
- **何时分片**：预计单父节点挂载数百实体时，在 userland 组合固定数量的子 `Dock` 分片，每个分片
  保持 **`<= 255` 实体**（比 256 槽位上限再留 1 个安全边际），避免进入 `INVALID` 慢比较与整堆退化。
  下面是可直接复制到消费方代码里的配方（遵循 ADR 0004 Auto-first；按 ADR 0007 核心库不附带、也不
  恢复 `examples/` 目录，内建库也不新增分片类型）：

```lua
local spoke = require("common.packages.spoke.api")

local SHARD_COUNT = 4      -- 固定分片数：父节点下只有 4 个子 Dock，远低于 256 槽位上限
local MAX_PER_SHARD = 255  -- 业务侧约束：每个分片同时存活 <= 255 个实体，留 1 槽安全边际

local shards = {}

-- Auto-first（ADR 0004）：默认 Auto 树 + 组合根 Effect；挂载窗口内创建固定数量子 Dock。
local root = spoke.Effect.new("RosterRoot", function(s)
  for i = 1, SHARD_COUNT do
    shards[i] = s:dock("shard-" .. i)
  end
end)
local tree = spoke.SpokeTree.spawn("RosterTree", root) -- Auto 树 spawn 返回时初始挂载已同步完成

-- 稳定数值业务 ID（如 role_id）对分片数取模：同一 ID 始终命中同一分片，
-- 因此 drop 仅凭稳定 ID 就能定位回同一分片和同一个 Dock 键。
local function route(entity_id)
  assert(type(entity_id) == "number", "entity_id must be a stable number")
  local dock = shards[(entity_id % SHARD_COUNT) + 1]
  local key = tostring(entity_id) -- 非空字符串键，不用可能为空的 Unit.Name
  return dock, key
end

local function add_entity(entity_id, make_epoch)
  local dock, key = route(entity_id)
  dock:call(key, make_epoch(key))
end

local function remove_entity(entity_id)
  local dock, key = route(entity_id)
  dock:drop(key)
end

-- 使用示例：
add_entity(1001, function(key)
  return spoke.LambdaEpoch.new("entity-" .. key, function(s)
    -- 在这里挂载该实体的 Reactive 子结构；返回 tick 函数或 nil。
    return nil
  end)
end)
remove_entity(1001)
-- 销毁整棵组合树时仍走普通生命周期（ADR 0004 多棵小树各自管理）：
-- tree:dispose()
```

- **分片后的全局顺序**：全局执行顺序变为 **shard-major**——先按分片顺序（`shard-1`、`shard-2`…）
  依次执行各分片，片内仍保持原有的 attach order（先 `call` 先执行，drop 墓碑重排不改变相对先后）；
  跨分片的全局插入先后顺序不再保留。若业务要求严格全局插入序，请使用单个 `Dock`（接受 256 槽位
  限制或偶发慢路径）而不是分片。

## 生命周期

- **Auto 树 spawn 即挂载**：`SpokeTree.spawn` 返回时初始渲染已同步完成，无需额外动作。
- **Manual 树 spawn 后要补一次 `tree:flush()`**：spawn 只同步跑 root Init，Effect 块等
  首个 Tick；不补的话早于首帧的宿主事件会撞上未挂载的结构（nil dock）。
- **退出/换场景要显式 `tree:dispose()`**：宿主不会替你拆树（上游对应物：
  MonoBehaviour `OnDestroy → Dispose`，场景卸载也要手动通知）。玩法结束、面板销毁时
   dispose 对应的树，detach 会逆序清理整棵子树。
- **需要原子挂载时用 `options.rollback_on_error`**：构造失败时自动拆干净整棵树，
  调用方不必手动清理半截挂载的资源。用法见下一节。

## 错误边界

核心已内置三层错误边界（Epoch fault 包装 → SpokeTree 置 faulted 停 flush →
SpokeRuntime `xpcall` 兜底记日志不 rethrow，见 ADR 0002）。宿主侧**不要**再用 pcall
包 flush/事件回调——fault 会记录在树上（`tree.fault`），换 `SpokeError.log` 可接管日志。

默认构造行为保持 ADR 0002 不变：bootstrap 出错时不向宿主抛错，只返回单个 `tree`，
设置 `tree.fault` 并记日志，树仍保持挂载，失败前注册的 `s:use` 与 `on_cleanup` 资源
留到调用方手动 `tree:dispose()` 才释放。用默认构造挂载时必须检查 `tree.fault`，非空则
自行 `tree:dispose()`。

要求挂载要么完整成功、要么完全不挂载时，在 `services` 之后显式传
`options = { rollback_on_error = true }`。参数只按位置区分，不会根据 table 键名把
`services` 当成 `options`。不传 `services` 也要占位的写法是传 `nil`：

```lua
local tree, err = spoke.SpokeTree.spawn(root, services, { rollback_on_error = true })
if err then
	-- err == tree.fault。tree、tree.main 和已挂载的子 Epoch 都已 detach，无需再清理。
	return
end
-- 挂载成功，可以继续驱动或注册宿主回调。
```

- 各入口的 `options` 位置：`SpokeTree.spawn([name,] root [, services [, options]])`、
  `spawn_eager`、`spawn_manual` 相同。`SpokeTree.new` 为
  `SpokeTree.new([name,] root [, mode [, layer [, services [, options]]]])`，`options`
  仍是尾部最后一个参数（无 `name` 时第 5 个，有 `name` 时第 6 个）。
- `options` 传了值就必须是 table 或 `nil`，其他类型会在 bootstrap 前抛参数类型错误。
  只有 `rollback_on_error == true` 启用回滚，`false`、`nil` 或缺省都走默认路径。
- 开启回滚后，只有逃逸出 root `Init` 的错误才触发回滚，包括未被用户内部 `pcall`
  吞掉的嵌套 `s:call` 子 Epoch Init 错误。错误仍会记日志并写入 `tree.fault`，不会重抛。
  回滚在 `Bootstrap` 与 `Init` 虚拟帧全部弹出、帧栈深度恢复后执行一次 `tree:dispose()`，
  资源和清理回调按 LIFO 各执行一次。之后重复调用 `tree:dispose()` 幂等。
- 若用户在 Init 内部用 `pcall` 捕获子 Epoch 挂载错误且不再抛出，bootstrap 视为成功，
  只返回单个健康的 `tree`，不会触发整树回滚。开启 `rollback_on_error` 但 bootstrap
  成功时同样只返回单个 `tree`（第二返回值为 `nil`），后续 `flush` 与 `dispose` 照常。
