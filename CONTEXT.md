# CONTEXT — spoke

Glossary of the domain language for this project. Implementation details do not belong here.

## The effort

- **Spoke** — the C# reactive runtime being ported (source: <https://github.com/Adam4lexander/Spoke>; local clone: `/Users/billyq/Dev/UnityProjects/Spoke`). The upstream.
- **spoke** — this repo: the Lua 5.4 port of Spoke, targeting the 蛋仔 host.
- **蛋仔宿主 (host)** — the Eggy Party UGC Lua environment: Lua 5.4, single-threaded synchronous execution, host globals `GlobalAPI` / `GameAPI` / `SetTimeOut` / `EditorAPI`, EUI node-tree UI.
- **monopoly** — sister project (`/Users/billyq/Dev/work/gitea/monopoly`) on the same host; the prior art for Lua foundations (scope, memo, class) and conventions.

## Runtime layer

- **Epoch** — the core primitive. A unit of work with a three-phase lifecycle: Init / Tick / Detach.
- **Attachment (attachEvents)** — a record hanging off an Epoch's Init or Tick window (Cleanup / Handle / Use / Call / Export). Init attachments live for the epoch's lifetime; Tick attachments roll back and rebuild before each Tick.
- **Ticker** — an Epoch subclass acting as an execution gateway: holds a priority queue of child epochs awaiting Tick, paced by its OnTick callback.
- **SpokeTree** — the root Ticker of one tree. Auto mode is driven by SpokeRuntime; Manual mode is driven by the user calling `.Flush()` / `.Tick()`.
- **SpokeRuntime** — the global (thread-static) coordinator: cross-tree scheduling, FlushLayer priorities, oscillation guard, virtual call stack.
- **FlushLayer** — SpokeRuntime's priority mechanism for scheduling multiple trees.
- **Dock** — an Epoch that can dynamically Call/Drop keyed child epochs outside the Init/Tick windows.
- **LambdaEpoch** — an Epoch declared by composing functions, no subclassing.
- **Tree coordinates** — an epoch's position in its tree, used to sort execution order within an epoch. Upstream: `PackedTreeCoords128` (128-bit, 16 levels × 256 wide). In spoke: the same 128-bit form simulated as an immutable `{hi, lo, depth}` value object compared with `math.ult` — capacity unchanged (ADR 0001).

## Reactive layer

- **Trigger** — an event emitter; subscriptions use tombstones + deferred compaction, re-entrant invocations queue.
- **State** — a readable/writable reactive value; notifies subscribers only on actual change.
- **Computation** — abstract base for the reactive computations; its DependencyTracker manages static + dynamic trigger dependencies.
- **Effect** — a Computation that runs on mount and re-runs on trigger; cleans up before each Tick.
- **Reaction** — an Effect that skips its first run.
- **Memo** — a pure derived value; recomputes only when dependencies change.
- **Phase** — a conditional Effect; its block runs only while `mountWhen` holds.

## Packaging

- **Package** — `common/packages/` 下的一个目录：目录名即模块命名空间的一段，整块交付、整块覆盖，仓库是唯一真源。不专指官方包——官方作者版包与自研库同处这一层（ADR 0009）。
- **Require prefix** — 库内所有 `require` 的固定前缀 `common.packages.spoke.`：仓库根即模块根，同一个模块名在测试里和在消费方里逐字相同。
- **Facade** — 包对外的唯一入口 `api.lua`。不靠目录折叠加载，消费方写 `require("common.packages.spoke.api")`。

## Cross-cutting

- **Export / Import** — how an epoch exposes values to (and consumes values from) its ancestors. In spoke the key is a **string** (`s:export("key", val)`), not a type.
