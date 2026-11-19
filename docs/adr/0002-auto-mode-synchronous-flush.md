# Auto 模式：同步 inline flush，核心零宿主依赖

> **目标宿主已切换为 SE 世界编辑器**（[ADR 0011](0011-se-is-the-only-target-host.md)）。
> 本文写于切换前：文中"宿主无每帧回调"的前提在 SE 下不成立（SE 有 `RunService.Heartbeat`），
> **Auto-first 的结论不变**；`EVENT.REPEAT_TIMEOUT` 等原点版举例按历史记录读。

#4 的调研把宿主事实摆成了"Auto 模式该挂 `EVENT.REPEAT_TIMEOUT` 周期计时器"，但细读上游后这层推论不成立：`SpokeRuntime` 是**调度即排空**的同步语义——`state.Set` → Trigger Invoke → `Batch` → `Release` → `TryFlush` 在同一调用栈里把 pending 树全部 flush 完才把控制权还给宿主；Unity 集成层（`SpokeUnityBootstrap`）只接管日志，没有任何 Update/帧驱动。所以 spoke 的 Auto 模式决定为**忠实同步 inline flush**：核心不注册任何宿主定时器、不依赖任何宿主全局，纯 Lua、busted 本机可测；想要帧节拍的场景在 userland 组合（Manual 树 + `SetTimeOut`/`REPEAT_TIMEOUT` 回调里调 `flush()`），helper 不进核心。这与 effort 的"忠实全量移植"取向一致，也保住上游的振荡守卫、嵌套 flush、FlushLayer 排序语义——延后一拍的 flush 会改变这些语义。

## Considered Options

- **`EVENT.REPEAT_TIMEOUT` 帧节拍驱动（#4 调研的推荐）** — 宿主无每帧回调，这是唯一重复原语，但作为 Auto 驱动会让 flush 晚一拍，偏离上游"调度即排空"，且振荡守卫/嵌套 flush 语义随之变形。已否决为**核心**驱动；作为 userland 帧节拍模式保留。
- **同步 flush + 内置帧节拍 Ticker 类型** — 扩大公共面（上游无此类型），核心引入宿主依赖。已否决。

## Consequences

- 核心库零宿主全局依赖；`tests` 本机 lua5.4 可跑，无需模拟宿主。
- 错误边界三层镜像上游：Epoch 层把用户块错误包成 SpokeException（带虚拟栈快照）沿 ticker 链冒泡并逐个置 faulted；`SpokeTree` OnTick 层捕获 SpokeException → 置树 faulted、记日志、中断本次 flush（树永久 faulted，不自动复活）；`SpokeRuntime` `_tick_tree` 层 `xpcall` 兜底记日志不 rethrow（宿主 `enable_error_interruption_mode` 可能默认开，该边界不可省）。`SpokeError` 为模块级可替换函数，默认 `print` + `debug.traceback`，绝不向宿主抛。
- Manual/Auto 同宿主混用允许，语义逐字移植（Manual 树对 runtime 调度器不可见；Manual `flush()` 期间 runtime 仍可能同步排空 pending Auto 树——上游行为）。

来源：wayfinder ticket [#11 决定 Auto 模式的宿主接入方式](http://lzxsvn:3000/qinyuanj/spoke/issues/11)。
