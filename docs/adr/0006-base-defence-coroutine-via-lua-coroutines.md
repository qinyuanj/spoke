# 05_BaseDefence 移植：s.Coroutine 用 Lua 原生 coroutine 忠实移植

> 本文的 coroutine 方案仍适用于消费方示例；因为 [ADR 0007](0007-library-source-tree-excludes-examples.md)
> 移除了本仓库的 `examples/`，该扩展不再随 spoke-lua 分发。

05_BaseDefence 的 `s.Coroutine` 不是 Spoke 库的一部分，而是示例自带的 42 行 `EffectBuilder` 扩展（`SpokeExtensions.cs`）：把 Unity 协程挂在宿主 `SpokeBehaviour` 上，effect 卸载时 `StopCoroutine`。全示例 20+ 处使用，yield 模式只有两种——`yield return null`（每帧循环）与 `WaitForSeconds`（定时延迟）。移植决定为**示例本地写 `s:coroutine()` 扩展，用 Lua 原生 coroutine + 轻量 yield 协议**（`yield()` 等一 game tick、`wait_seconds(n)` 定时），effect 卸载经 `on_cleanup` 停止。蛋仔宿主的"无 coroutine 主流程"只约束宿主如何驱动 Lua，不禁止库/示例内部用 Lua coroutine 做协作式状态机。推进节拍：headless 验证由 host-mock 的 ticker 驱动；真机由宿主帧回调驱动（FS 宿主 = `EVENT.REPEAT_TIMEOUT` frame_pacing 模式（#15，驱动器不进核心库）；SE 宿主 = `RunService.Heartbeat` 固定步长积累；生产树形态按 ADR 0004 为 Auto）。

## Considered Options

- **全部改写为 Effect/Reaction/Trigger（响应式重写）** — 更"宿主原生"，但 20+ 处逐一重写偏离"忠实架构"取向（#18 Q2），且炮塔轮换、命中闪烁这类时序状态机用响应式重写表达力差、验证不了上游的结构对应关系。已否决。
- **frame_pacing 回调 + 手写状态机** — 每个协程点手工拆解为 tick 回调 + 状态字段，无统一扩展。同样偏离上游结构，且 20+ 处各写各的。已否决。

## Consequences

- 上游 20+ 个 `s.Coroutine` 使用点在移植版保持结构对应，直接压测 Effect / OnCleanup / Phase 机制——这正是移植示例的目的。
- yield 协议只需覆盖两种模式（等一 tick / 定时），实现面小。
- `s:coroutine` 属于示例代码（`examples/base_defence/`），不进核心库公共面（#2 的 13 类不变）。
- CollisionWorld 的每帧 tick（上游唯一的 `LateUpdate`）由同一个 game-tick 驱动器推进，不单独设机制。
- 真机部署时的节拍质量（宿主帧回调的最小间隔与稳定性，如 FS 宿主 REPEAT_TIMEOUT 最小间隔、SE 宿主 Heartbeat 帧间隔波动）未在本机验证；无头验证只保证逻辑正确性。

来源：wayfinder ticket [#18 规划 05_BaseDefence 移植：宿主等价物与范围切分](http://lzxsvn:3000/qinyuanj/spoke-lua/issues/18)。
