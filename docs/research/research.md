# 调研汇报

> **本文记录原点版（帧同步）宿主的调研，非目标宿主。**目标宿主后来切换为 SE 世界编辑器（[ADR 0011](../adr/0011-se-is-the-only-target-host.md)），正文保留原样。

---

## Spoke 运行时深度分析

上游仓库：<https://github.com/Adam4lexander/Spoke>

### 架构层次（从底到顶）

**Runtime层（`Spoke.Runtime`）**

| 类| 职责 |
|---|---|
| `PackedTreeCoords128` | 128bit 树坐标，最多 16 层×256宽，用于epoch执行顺序排序 |
| `SpokeHandle` | 零GC 清理句柄，`id + onDispose` 两字段结构体 |
| `Heap<T>` | 标准最小堆，用于调度队列 |
| `SpokePool<T>` | 对象池，减少GC |
| `Epoch` | **核心原语**。三段生命周期：Init / Tick / Detach。维护 attachEvents 列表（Cleanup/Handle/Use/Call/Export五种记录）。Init附件永久存活，Tick附件每次Tick前回滚重建|
| `Ticker` | Epoch 子类，作为"执行网关"。维护待Tick子epoch的优先队列，通过 OnTick 回调控制节奏 |
| `SpokeTree<T>` | 根 Ticker。Auto模式由 SpokeRuntime 驱动；Manual模式用户手动调`.Flush()` / `.Tick()` |
| `SpokeRuntime` | 全局单例协调器（线程静态）。管理跨树调度、FlushLayer 优先级、振荡守卫（100次上限）、虚拟调用栈 |
| `Dock` | 特殊 Epoch，支持在 Init/Tick 窗口外动态 Call/Drop带 key 的子epoch |
| `LambdaEpoch` | 用函数组合式声明 epoch，无需继承 |

**Reactive 层（`Spoke.Reactive`）**

| 类 | 职责 |
|---|---|
| `Trigger<T>` | 事件发射器，订阅列表用墓碑标记+延迟压缩，再入时排队 |
| `State<T>` | 可读写响应式值，值变化才通知订阅者（引用/值相等跳过） |
| `Computation` | 抽象基类。`DependencyTracker` 管理静态+动态trigger依赖 |
| `Effect` | 挂载即跑，trigger触发重跑，Tick前回滚清理 |
| `Reaction` | 与Effect相同但跳过首次执行 |
| `Memo<T>` | 纯函数派生值，依赖变化才重算 |
| `Phase` | 条件Effect，`mountWhen` 为true才执行块 |

**关键执行流程**

```
state.Set(v)
  → trigger.Invoke(v)
    → SpokeRuntime.Batch(flush)
      → Computation._requestTick()
        → ticker.Schedule(epoch)
          → SpokeRuntime.Schedule(tree)
            → TryFlush()
              → tree.OnTick: ticker.TickNext()
                → epoch.Tick()
                  → DetachFrom(tickIndex)  ← 回滚上次Tick附件
                  → tickBlock(s)           ← 用户代码重建
```

---

## 蛋仔 Lua 环境分析

### 平台约束

- **Lua 5.4**（工具链路径确认）
- **单线程同步执行**，无coroutine主流程
- 宿主全局变量：`GlobalAPI`、`GameAPI`、`SetTimeOut`、`EditorAPI`
- EUI节点树UI 系统（节点ID操作，非DOM）
- 角色多人（role-based multiplayer）

### 项目已有的基础设施（monopoly）

monopoly（同宿主的姊妹项目）

| 模块 | 与Spoke对应 |
|---|---|
| `src/foundation/scope.lua` | ≈ Epoch的Init附件机制（`defer`/`fork`/`destroy`，倒序清理，错误聚合） |
| `src/foundation/memo.lua` | ≈ Memo（惰性快照比对，但无trigger依赖追踪，显式调用） |
| `src/foundation/class.lua` | 极简单继承OOP，`Class(name)` → `ClassName:new(...)` |
| `src/foundation/ports/runtime_ports.lua` | 依赖注入端口模式 |
| busted | 测试框架：`describe("Foo", function() it("xxx", function() ... end) end)` |
| mutate4lua-manifest | 每个文件末尾的元数据注释块 |

### C# → Lua 的核心映射挑战

| 问题 | 解决方案 |
|---|---|
|泛型 `State<T>` / `Trigger<T>` | duck-typing，值比较改为 `~=` 或自定义 equals |
| `Export<T>` / `Import<T>` 用类型做key | 改用**字符串 key** (`s:export("key", val)`) |
| `struct`（SpokeHandle等） | 普通table |
| `IDisposable` | 返回cleanup函数，或接入Scope:defer |
| `PackedTreeCoords128` | 简化为整数数组坐标 `{1, 2, 3}` + 字典序比较，深度超限走parent链回退 |
| `Heap<T>` | 纯Lua最小堆实现 |
| 虚拟调用栈（frame tracking） | module级`_frames` 数组 |

---

## 需要确认的问题

在写spec之前，有几个设计决策需要你拍板：

1. **Export/Import key 类型**：用字符串key（更Lua），还是用table identity作key（更接近C#类型语义）？

2. **SpokeRuntime 是否保留FlushLayer 多树调度**？monopoly只用单树，可以先裁掉只做单树Manual模式，后续按需加Auto多树。

3. **Reactive层是否全量移植**？Phase / Reaction / Effect\<T\> 在monopoly项目里目前没用上，只有Trigger + State + Effect + Memo用得到。

4. **坐标系简化程度**：PackedTreeCoords128 可以直接用整数数组+字典序比较替代（性能差一些但实现简单），或者用Lua的位操作模拟packed。

5. **`mutate4lua-manifest` 块**：spoke要跟进这个惯例吗？
