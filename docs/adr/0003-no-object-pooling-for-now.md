# 不做 SpokePool 式对象池：忠实行为而非分配策略

上游 Spoke 确有 `SpokePool<T>`，但全上游只有 3 个实例，池的都是 `List<T>` 临时容器（`SpokeRuntime` 的 on_pop 回调列表、`Trigger` 按函数退订的 id 收集表、`SpokeIntrospect` 的子节点遍历表）；Epoch、Handle、坐标等核心对象一个都没池化。池的存在理由是 .NET GC（"Zero GC" 宣传针对 struct + 临时容器），其收益不迁移到 Lua 5.4 增量 GC。蛋仔宿主侧没有已知的内存上限、GC 暂停预算或性能验收标准，`docs/spec.md` §4.5 早已把池定位成"有具体性能需求再做"的可选优化。据此拍板：**spoke-lua 现在不做任何对象池**；"忠实全量移植"忠实的是行为语义，不是分配策略——照搬上游那 3 个池属于 cargo cult。

## Considered Options

- **照搬上游 3 个临时容器池** — 行为完全不可见的内部优化，收益绑定 .NET GC 行为，对 Lua 5.4 是 cargo cult。已否决。
- **先建微基准/分配计数设施，用数据拍板** — 仓库目前无 benchmark 设施；在没有任何性能症状、宿主约束空白的前提下先建测量设施是倒挂。已否决；测量留到触发条件出现时用真实场景做。

## Consequences

- 重访触发条件（满足任一即重开本决策）：蛋仔真机 profile 显示 GC 热点落在库内部分配；或具体帧预算不达标且归因到分配压力。
- 给未来重访者留的热点路标（侦察结论，按定性频率排序）：`effect.lua` 返回 signal 时每 tick 重建 `LambdaEpoch` 整棵子树（最重）；`SpokeHandle`（每次 subscribe/use 一个小表，量最大）；`EffectBuilder`/`MemoBuilder`/`Epoch.Builder`/`Ticker.TickContext`（每 tick 的短生命周期小表）；Epoch attachment record（`{kind, value}`）；`Trigger._dispatch_list`（已有复用逻辑）。
- 若重访：第一优先级是上述小表/闭包，而非 Epoch/State/Trigger 本体——上游也未池化核心对象，重置成本与引用泄漏风险高。
- `PackedTreeCoords` 虽在热路径，但 (hi, lo, depth) 组合爆炸，简单池化收益不确定，需实测再定。

来源：wayfinder ticket [#14 决定性能与分配策略：Lua 里是否做 SpokePool 式对象池](http://lzxsvn:3000/qinyuanj/spoke-lua/issues/14)。
