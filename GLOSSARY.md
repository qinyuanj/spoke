# GLOSSARY — spoke

Glossary of the domain language for this project. Implementation details do not belong here.

## The effort

- **Spoke** — the C# reactive runtime being ported (source: <https://github.com/Adam4lexander/Spoke>). The upstream.
- **spoke** — this repo: the general-purpose Lua 5.4 port of Spoke.

## Runtime layer

- **Epoch** — the core unit of work with a three-phase lifecycle: Init, Tick, and Detach.
- **Attachment (attachEvents)** — a record hanging off an Epoch's Init or Tick window (Cleanup, Handle, Use, Call, Export). Init attachments live for the epoch's lifetime; Tick attachments roll back and rebuild before each Tick.
- **Ticker** — an Epoch subclass acting as an execution gateway: holds a priority queue of child epochs awaiting Tick, paced by its OnTick callback.
- **SpokeTree** — the root Ticker of one tree. Auto mode is driven by SpokeRuntime; Manual mode is driven by the user calling `:flush()` or `:tick()`.
- **SpokeRuntime** — the global module-level coordinator: cross-tree scheduling, FlushLayer priorities, oscillation guard, virtual call stack.
- **FlushLayer** — SpokeRuntime's priority mechanism for scheduling multiple trees.
- **Dock** — an Epoch that can dynamically Call or Drop keyed child epochs outside the Init and Tick windows.
- **LambdaEpoch** — an Epoch declared by composing functions without subclassing.
- **Tree coordinates** — an epoch's position in its tree, used to sort execution order within an epoch. Upstream: `PackedTreeCoords128` (128-bit, 16 levels by 256 wide). In spoke: the same 128-bit form simulated as an immutable `{hi, lo, depth}` value object compared with `math.ult`, keeping the same capacity (ADR 0001).

## Reactive layer

- **Trigger** — an event emitter; subscriptions use tombstones plus deferred compaction, and re-entrant invocations queue.
- **State** — a readable and writable reactive value; notifies subscribers only on actual change.
- **Computation** — abstract base for the reactive computations; its DependencyTracker manages static and dynamic trigger dependencies.
- **Effect** — a Computation that runs on mount and re-runs on trigger; cleans up before each Tick.
- **Reaction** — an Effect that skips its first run.
- **Memo** — a pure derived value; recomputes only when dependencies change.
- **Phase** — a conditional Effect; its block runs only while `mountWhen` holds.

## Packaging

- **Package root** — `spoke/` at the repository root, loadable from any standard Lua 5.4 `package.path` (`?.lua;?/init.lua`) with zero external dependencies (ADR 0014).
- **Require prefix** — `spoke.` for all internal modules (`spoke.runtime.*`, `spoke.reactive.*`).
- **Facade** — `spoke/init.lua`, loaded with `require("spoke")`.

## Cross-cutting

- **Export / Import** — how an epoch exposes values to (and consumes values from) its ancestors. In spoke the key is a **string** (`s:export("key", val)`), not a type.
