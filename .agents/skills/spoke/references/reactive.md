# Reactive 开发参考

权威契约：`docs/spec.md` §5、§6。Reactive 类型也是 Epoch，生命周期、坐标和故障规则与 Runtime 相同。

## API 与责任

| 类型 | 责任 | 最容易遗漏的语义 |
| --- | --- | --- |
| Trigger | 事件发射与订阅 | 起始快照、FIFO 重入、订阅者错误隔离、整次 invoke batch |
| State | 可写响应式值 | 只在实际变化时通知；默认 `==`，table 按身份比较 |
| Computation | 静态与动态依赖管理 | 动态读取槽位、换绑、裁剪和 stale callback 抑制 |
| Effect | 挂载即运行，依赖变化后重跑 | 上轮 attachments 先逆序清理；可返回 signal |
| Reaction | 跳过首次运行的 Effect | mount 时安装静态订阅，但 block 等首次触发 |
| Memo | 纯派生值 | 相同结果不通知；builder 只有 `d` 与 `on_cleanup` |
| Phase | 条件挂载块 | false 时清理并移除动态依赖，true 时全新挂载 |

## Trigger 与 State

Trigger dispatch 固定事件开始时的订阅者集合：事件中新增者本轮不跑，移除者本轮仍跑，但之后排队事件不再跑。同一函数可多次订阅；callback unsubscribe 删除匹配项，handle 只删除自己的订阅。重入 `invoke` 排队而非递归。每个 subscriber 独立隔离错误。

State 的初始值不通知；`update(fn)` 以当前值计算并走 `set`。需要结构相等时由调用方传 `equals(old, new)`，核心不实现任意 table deep equality。命名单元且初值为 nil 时，构造参数必须同时传 name 和 nil，避免把单字符串当作 initial value。

## 动态依赖：按槽位思考

每次 computation run：

1. `begin_dynamic` 开始新的读取序列。
2. 第 N 次 `s:d(signal)` 对应第 N 个槽位；首次读取建立订阅，不同 signal 换绑，相同 signal 保留。
3. 本轮未再读取的尾部槽位退订。
4. 只有本轮已重新读到该槽位，其回调才有效；旧 signal 在换绑中途触发属于 stale，不额外调度。
5. `end_dynamic` 走 finally 等价路径，即使用户 block 抛错也结束本轮跟踪。

同一 signal 读两次占两个槽位，tracker 可收到两个回调；合并成一次 Tick 是 Epoch 的职责，不要在 tracker 层错误去重。

相关测试集中在 `tests/reactive/computation_spec.lua` 和 `effect_spec.lua`，包括换绑、尾部裁剪、stale mid-rerun、重复读取和异常后的 finally。

## Builder 与组合

EffectBuilder 除 Epoch attachments 外提供 `d`、`subscribe`、`memo`、`effect`、`reaction`、`phase`、`dock`。子 computation 是 owning block 的 attachment，随本轮一起清理和重建。窗口外需要动态结构时捕获 Dock，而不是捕获 EffectBuilder。

MemoBuilder 刻意更窄，保持 selector 纯派生。需要挂载子结构、订阅额外事件或拥有资源时，通常应使用 Effect，而不是放宽 Memo。

Effect block 返回 nil 时是副作用；返回 signal 时 Effect 镜像其 `now/subscribe/unsubscribe`，重跑返回 nil 会把输出重置为 nil。旧 signal 的订阅必须随本轮 attachments 清理。

## 测试重点

- 静态订阅贯穿 computation 生命周期，动态订阅只保留本轮读取。
- cleanup 先于新 block；Reaction 没有首次动态依赖。
- Memo 的相等重算不向下游通知，首次 nil 到值的转换按本仓契约通知。
- Phase false 时额外 trigger 可调度，但 block 不运行且不保留动态依赖。
- 一个 Effect 读写同一 State 可自我激发；振荡 guard 的具体边界见 Runtime 参考和规格 §6。
