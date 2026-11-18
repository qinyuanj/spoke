# Runtime 开发参考

权威契约：`docs/spec.md` §3、§4、§6。术语见 `CONTEXT.md`；坐标与 Auto 模式分别见 ADR 0001、0002。

## 模块地图

| 范围 | 源码 | 镜像测试 |
| --- | --- | --- |
| Epoch 与 attachment | `runtime/epoch*.lua`、`lambda_epoch.lua` | `tests/runtime/epoch_spec.lua`、`lambda_epoch_spec.lua` |
| 执行网关与根树 | `ticker.lua`、`spoke_tree*.lua`、`tree_queue.lua` | `ticker_spec.lua`、`spoke_tree_spec.lua` |
| 跨树调度 | `spoke_runtime.lua`、`runtime_frames.lua` | `spoke_runtime_spec.lua` |
| 动态 keyed 子树 | `dock.lua`、`dock_slots.lua` | `dock_spec.lua` |
| 顺序 | `packed_tree_coords.lua`、`ordering.lua`、`heap.lua` | 对应 `*_spec.lua` |
| 故障与诊断 | `spoke_exception.lua`、`spoke_error.lua`、`spoke_introspect.lua`、`introspect_*.lua` | 对应 specs |

上述路径中的 `runtime/` 位于 `common/packages/spoke/` 下。

## 生命周期与所有权

- `init(self, s)` 可返回 `tick_fn`。Init 内 `s:call(child)` 会同步完成 child Init，然后才返回。
- Epoch 在 Init 结束记录 attachment 边界。每次 Tick 先逆序拆除边界后的记录，再执行 tick fn；Init 记录不随 Tick 重建。
- `use` 拥有 handle、disposable 或 cleanup function；`on_cleanup` 添加逆序清理动作。一个清理失败仍须继续其余清理。
- `export` / `import` 使用非空字符串 key 和词法向后查找。后声明的 export 会遮蔽先前值，但早先 sibling 看不到晚声明值。
- builder 在窗口外应报错；`ports:request_tick()` 可捕获，detached/faulted 后为 no-op。
- `epoch:detach()` 是本仓公共扩展，幂等；活动 frame 内的拆除延迟到 frame pop。

## Ticker、Tree 与 Runtime

- 每个 Epoch 向最近祖先 Ticker 请求 Tick；重复请求合并。Ticker 和 Reaction 不自动 arm 首 Tick。
- 自定义 Ticker 的 `bootstrap` 返回 root，OnTick 至少 `tick_next()` 一次或 pause，防止空调用形成死循环。
- `SpokeTree.spawn` / `spawn_eager` 是 Auto，layer 分别为 0 / -1；`spawn_manual` 由用户驱动。
- Manual `tick()` 只交付一个 pending Epoch，`flush()` 排空；两者拒绝重入。Manual spawn 后通常需要首次 `flush()` 才完成 Effect 等挂载。
- Auto 在同一调用栈同步排空。跨树按 flush layer、spawn timestamp 排序；nested batch 只有最外层 release 才排空。
- Runtime 有 100 次调度振荡 pass guard；单树有 1000 次 coordinate regression guard。不要用它们推断“单个 Effect 自我激发一定会被拦住”，本仓契约明确保留上游这一边界。

## 坐标与 Dock

- Packed 坐标保持 128 bit：`hi`、`lo`、`depth`，16 层、每层 8 bit、索引 0..255。
- 比较顺序为 unsigned hi、unsigned lo、depth；高位用 `math.ult`。`INVALID` 吸收 extend。
- Init attachment 的 child 排在 parent Tick cursor 前；Tick attachment 排在后。所有 attachment record 都占坐标位置，不只是 child。
- 任一 cursor Invalid 时用完整 `coord_index`、`tick_index`、`depth` 沿 parent 链比较，深树和宽树不能静默错序。
- Dock key 是非空字符串；replace 先拆旧 child 再挂新 child。drop nil、空串或缺失 key 是 no-op，其他非字符串 key 抛错。
- Dock slot 超过 255 且至少一半可回收时压缩；重排必须刷新整个移动子树（含嵌套 Dock）的坐标。

## 故障边界

用户 Init/Tick 错误包装为带 frame 快照的 `SpokeException`，沿 Ticker 传播。未捕获 fault 到树边界后记录、置 faulted 并停止 flush，树不自动复活；最终 Runtime 边界不向宿主 rethrow。cleanup/dispose 与 logger 错误按本仓的防御性偏离隔离。

修改这些区域时，优先从 `docs/spec.md` §6 的十个规范场景建立测试清单。
