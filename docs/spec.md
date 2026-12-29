# spoke Port Specification

Status: implementation contract for the `Wayfinder Map: Spoke -> Lua 5.4 full faithful port`.

This document is the acceptance contract for the Runtime and Reactive implementation tickets.
It describes the observable behavior that must be preserved from the upstream Spoke C# runtime,
then records the Lua-specific interface choices already made by the map.

## 1. Destination and Scope

The destination is a usable, testable Lua 5.4 library that faithfully ports the upstream Spoke
Runtime and Reactive layers for the 蛋仔 SE (world editor) Lua host:

- `common/packages/spoke/runtime/` contains the execution tree and scheduler.
- `common/packages/spoke/reactive/` contains triggers, state, computations, and reactive variants.
- `tests/` contains busted specs runnable by the repository's local tool tree.
- The core library has no dependency on the SE host: no service lookups, no `RunService.Heartbeat`
  subscription, no host timers, no host UI calls.

"Faithful" means preserving lifecycle, cleanup ordering, scheduling order, batching,
re-entrancy, fault boundaries, dependency tracking, and the upstream edge cases. It does not
mean preserving C# syntax, generic type parameters, delegate types, or identifier spelling.

The following are not part of this port:

- migration of the monopoly project to this library;
- an SE frame/timer adapter inside the core library;
- a Unity integration layer;
- a deep equality implementation for arbitrary Lua tables;
- a required object-pool optimization before behavior is correct.

## 2. Repository and Module Contract

### 2.1 Loading

The repository root is the module root. These paths must work in tests and in the 蛋仔 SE host.
The host sandbox removes the `package` library and restricts `require` to the script project
directory, so there is no `package.path` to configure on the host: the library's
`common/packages/spoke/` tree must be **physically placed** at `common/packages/spoke/` under
the consumer's script project root (via a pinned git submodule plus a deploy-time copy, or a
vendored byte mirror recorded at the same upstream commit SHA — see ADR 0013). SE's `require`
takes a directory-prefixed module path with no `.lua` suffix
and cannot cross ends (`server` cannot require `client`), so the package must sit under
`common/` — the both-ends directory — to be usable from either end.

The SE manual does not declare a Lua version; the sandbox was measured at Lua 5.4
(`print(_VERSION)`, see `docs/research/se-sandbox-probe-evidence.md`). The library only relies
on language features present since Lua 5.3 (bitwise operators, `math.maxinteger`), so the
documented floor is >= 5.3.

```lua
local spoke = require("common.packages.spoke.api")
local State = require("common.packages.spoke.reactive.state")
```

`common/packages/spoke/api.lua` returns the supported facade. A file returns one module table, and files
are named in `snake_case`. Type tables and their default names use the glossary's PascalCase
terms. Instance methods use `snake_case` and are called with `:`.

The facade exports:

```lua
spoke.Epoch
spoke.Ticker
spoke.SpokeTree
spoke.Dock
spoke.LambdaEpoch
spoke.SpokeHandle
spoke.Trigger
spoke.State
spoke.Effect
spoke.Reaction
spoke.Memo
spoke.Phase
spoke.EffectBuilder
```

`SpokeRuntime`, `EpochBuilder`, `TickerBuilder`, `MemoBuilder`, `Computation`,
`PackedTreeCoords`, `Heap`, `SpokeException`, `SpokeIntrospect`, and
logger/error helpers remain available through deep requires for the runtime
and advanced integrations, but are not part of the facade's stable beginner
surface. Upstream `SpokePool` and `ReadOnlyList` exist but are **not ported**
in spoke (see §4.5).

### 2.2 Lua values in place of C# types

- C# generic parameters become ordinary Lua values. A `Trigger` may carry any Lua value.
- A trigger subscriber may accept a payload or ignore its argument. The dispatcher calls it
  with the event payload; a no-payload function simply ignores that argument.
- A signal is any object providing `now`, `subscribe`, and `unsubscribe` with the semantics
  below. There is no runtime generic type check.
- An epoch is a table with the Epoch protocol. A disposable is a table with `dispose`, or a
  function accepted by `use` and invoked as cleanup.
- C# overloads become documented argument forms. An optional leading name is recognized where
  it is unambiguous; callback arguments are used to disambiguate callback-based constructors.

## 3. Runtime Model

### 3.1 Epoch lifecycle

`Epoch` is the primitive node. Every node in a tree is an epoch, including tickers and the
spoke tree itself. An epoch has three observable phases:

1. Attach: the epoch is attached to its parent and its `init` callback runs synchronously.
2. Tick: the `tick` callback returned by `init` runs when the epoch is scheduled.
3. Detach: all attachments are unwound in reverse declaration order and the epoch becomes
   detached.

An `init` callback has the shape:

```lua
function(self, s) -> tick_fn_or_nil
```

The returned tick function has the shape:

```lua
function(s)
  -- declare the attachments for this tick
end
```

`s` is valid only while the callback is executing. A captured builder used after its mutation
window has ended must raise an error instead of mutating the tree.

An epoch records the attachment index at the end of Init. Before every Tick, the runtime
detaches every attachment created at or after that index, in reverse order, and then invokes the
tick function. Init attachments survive all ticks and are detached only when the epoch itself
detaches. A nil tick function is allowed.

An epoch automatically requests its first tick after Init, except for `Ticker` and `Reaction`.
Repeated requests before the scheduled tick are coalesced. Requests from a detached or faulted
epoch are ignored.

The observable fields `name`, `is_detached`, and `fault` are read-only by convention. The
canonical comparison method is `epoch:compare_to(other)`.

`epoch:detach()` is a public spoke extension: upstream C# exposes detach only through the
internal `Epoch.Friend` interface (via `SpokeTree.Dispose`, `Dock.Drop`, or parent rollback).
In spoke it is idempotent (calling on an already-detached or never-attached epoch is a
no-op), defers the actual disposal to the end of the current frame when called from inside one
(`_detach_requested` is resolved when the frame pops), and leaves a stale record in the
parent's attachment list that the parent's rollback skips (child detach is a no-op by then).
`SpokeTree:dispose()` and `Dock:drop` are built on it.

### 3.2 Epoch attachment builder

The builder passed to Init and Tick provides:

```lua
s:use(resource) -> resource
s:call(epoch) -> epoch
s:export(key, value) -> value
s:import(key) -> value_or_error
s:try_import(key) -> found, value
s:on_cleanup(fn)
s:log(message)
s:ports() -> ports
```

The following rules apply to all attachment methods:

- `use` owns a `SpokeHandle`, a disposable table, or a cleanup function. It disposes the value
  when the attachment is rolled back or detached.
- `call` attaches an unattached epoch immediately. Init therefore runs before `call` returns.
  Attaching an already attached epoch is an error.
- `on_cleanup` adds a function that is called during rollback/detach. A cleanup error is logged,
  swallowed, and does not prevent later attachments from being unwound.
- `export` and import keys are strings. Export scope is lexical: lookup searches the
  current attachment list backwards, then earlier visible attachments in each ancestor. A later
  export shadows an earlier export with the same key. An earlier sibling cannot see a later
  export.
- `try_import` returns `false, nil` when no value is found. `import` raises when no value is
  found.
- `log` mounts a persistent structural `LambdaEpoch` child named `Log: <message>` via `call`;
  that child imports a `logger` service if present (otherwise falls back to the module-level
  `SpokeError.log` default path), emits `<message>` plus the current
  `SpokeIntrospect.tree_trace`, and logger errors are swallowed.

The `ports` object is the safe, capturable part of a builder:

```lua
local ports = s:ports()
ports:request_tick()
```

`ports:request_tick()` remains valid after the builder window closes, and is a no-op after the
epoch is detached or faulted. The builder itself is not valid after the window closes.

### 3.3 Epoch extension seam

Lua callers may use `LambdaEpoch` for composition. For custom runtime nodes, `Epoch.extend`
returns a concrete type whose `init(self, s)` method implements the lifecycle protocol:

```lua
local Epoch = require("common.packages.spoke.runtime.epoch")

local Counter = Epoch.extend("Counter", {
  init = function(self, s)
    local ports = s:ports()
    self.count = 0
    return function()
      self.count = self.count + 1
    end
  end,
})

local counter = Counter.new()
```

The exact metatable representation is implementation detail. The extension seam must preserve
the `init -> tick_fn`, `ports`, attachment, fault, and comparison behavior above. Custom types
may add a constructor, but construction must finish before the epoch is attached.

### 3.4 LambdaEpoch

`LambdaEpoch` is the functional concrete epoch:

```lua
LambdaEpoch.new(init_fn)
LambdaEpoch.new(name, init_fn)
```

`init_fn` receives the Epoch builder and returns the tick function or nil. It is equivalent to
an `Epoch` subclass without requiring a class declaration.

### 3.5 Ticker

`Ticker` is an Epoch that acts as an execution gateway. Every epoch sends its tick request to
the nearest ancestor ticker. A ticker owns a minimum heap of pending epochs ordered by
`epoch:compare_to`.

Custom tickers use `Ticker.extend` and implement:

```lua
bootstrap = function(self, s) -> root_epoch
```

The bootstrap builder supports the Epoch builder operations plus:

```lua
s:on_tick(fn)
s:loop_guard(max_passes)
s:ports() -> ticker_ports
```

`on_tick` is valid only during bootstrap. An OnTick callback receives a TickContext:

```lua
function(ctx)
  ctx:tick_next() -> epoch
end
```

An OnTick callback must call `tick_next` at least once or pause the ticker. Otherwise the ticker
raises an error to prevent an infinite flush loop. It may call `tick_next` repeatedly to drain
multiple pending epochs.

Every ticker has an infinite loop guard. Within one host entry, it counts each `tick_next` whose
minimum pending epoch sorts before the previously ticked epoch, or repeats the same non-Ticker
epoch. Repeating a nested Ticker is progress through its own queue and is left to that ticker's
guard. The count resets when the ticker runs out of pending work or control returns to the host.
After 1000 counted passes by default, `tick_next` faults through the normal error boundary.
`loop_guard(max_passes)` changes that budget during bootstrap; zero or less disables the guard.

Ticker ports are capturable after bootstrap:

```lua
ports:has_pending() -> boolean
ports:peek_next() -> epoch_or_nil
ports:pause()
ports:resume()
```

Pause prevents tick requests and OnTick callbacks from advancing the subtree. Resume schedules
the ticker when pending work exists. A ticker does not auto-arm a first tick; it is scheduled by
its pending descendants.

### 3.6 SpokeTree

`SpokeTree` is the root ticker and the public tree entrypoint:

```lua
SpokeTree.spawn(root [, services])
SpokeTree.spawn(name, root [, services])

SpokeTree.spawn_eager(root [, services])
SpokeTree.spawn_eager(name, root [, services])

SpokeTree.spawn_manual(root [, services])
SpokeTree.spawn_manual(name, root [, services])

SpokeTree.new(root [, mode [, layer [, services]]])
SpokeTree.new(name, root [, mode [, layer [, services]]])

SpokeTree.create(config)
```

`root` must be an unattached epoch. `services`, when supplied, is a table keyed by string;
each entry is exported before the root Init callback runs. For example,
`{ logger = logger }` is available through `s:try_import("logger")`. The positional
constructors end at `services` and take no trailing options argument.

`SpokeTree.create(config)` is the unambiguous entrypoint for options. `config` is a table with
this shape:

```lua
{
  name = "SpokeTree",        -- optional string, defaults to "SpokeTree"
  root = root_epoch,         -- required unattached Epoch
  mode = "Auto",             -- optional "Auto" | "Manual", defaults to "Auto"
  layer = 0,                 -- optional integer; defaults to 0, or -math.maxinteger when
                             -- mode == "Manual" and layer is omitted
  services = { ... },        -- optional table<string, any>
  options = { rollback_on_error = true }, -- optional SpokeTreeOptions table
}
```

`create` validates at the boundary before bootstrap: `config` must be a table; only `name`,
`root`, `mode`, `layer`, `services`, and `options` are allowed, and unknown keys (including a
top-level `rollback_on_error`) raise; `name` must be a string or nil; `mode` must be `Auto` or
`Manual`; `layer` must be an integer or nil; `services` must be a table or nil; `options` must
be a table or nil (the error text is `options must be a table or nil, got <type>`). `root` is
validated by the shared internal create path. `services = require("some.module")` works in a
config field because a table field keeps only the first return value. Service keys are never
inspected to infer options.

The convenience modes have these fixed scheduler settings:

| Constructor | Mode | Flush layer | Driver |
| --- | --- | ---: | --- |
| `spawn` | Auto | `0` | `SpokeRuntime` |
| `spawn_eager` | Auto | `-1` | `SpokeRuntime` |
| `spawn_manual` | Manual | `-math.maxinteger` | caller |
| `new` | `mode` (default `Auto`) | `layer` (default `0`) | mode |
| `create` | `config.mode` (default `Auto`) | `config.layer` (default `0`, or `-math.maxinteger` for Manual when omitted) | mode |

Tree observables are `main`, `flush_mode`, `flush_layer`, `fault`, and
`tree:has_pending()`.

Manual trees expose:

```lua
tree:tick()   -- deliver exactly one pending epoch
tree:flush()  -- drain all pending work
tree:dispose()
```

`tick` and `flush` are synchronous, are valid only on Manual trees, and raise on re-entrancy.
`tick` leaves later pending work queued. `flush` drains until stable, subject to the Ticker
loop guard. Disposal detaches the complete tree in reverse order. Disposal requested
while a callback is executing is deferred until the active frame finishes.

Auto trees reject explicit `tick` and `flush`. They flush synchronously when scheduled, so an
Auto tree's first tick and all work caused by a user-level state/trigger change complete before
the initiating call returns.

Construction runs root Init synchronously. A bootstrap/attachment error is recorded, logged, and
leaves the tree faulted rather than crashing the host. The tree remains faulted and does not
automatically revive. This default error boundary follows ADR 0002. The positional
constructors and `SpokeTree.create` without `options.rollback_on_error == true` return only
`tree`; the tree and `tree.main` stay attached, and partial attachments stay registered until
the caller calls `tree:dispose()`. Callers of the default path check `tree.fault` to detect
bootstrap failure. Only `options.rollback_on_error == true` enables rollback; `false`, `nil`,
or any other value disables it.

When rollback is enabled and an error escapes bootstrap, such as a root Init error or a nested
`s:call` child Init error not caught by user `pcall`, the constructor rolls back the whole tree.
It snapshots the rollback flag before Init runs, waits until the Bootstrap and Init virtual
frames have popped and the runtime frame depth has returned to its pre-bootstrap value, logs
the fault (pcall-wrapped so a logger failure cannot skip cleanup), sets `tree.fault`, and calls
`tree:dispose()` once without rethrowing. It returns two values, `tree` and `err`, where
`err == tree.fault`. After rollback, `tree.is_detached` and `tree.main.is_detached` are `true`,
partially initialized child epochs are detached, and registered `s:use` and `on_cleanup`
attachments run once in LIFO order. Calling `tree:dispose()` again does nothing. A bootstrap
that succeeds with rollback enabled returns only `tree` (the second result is nil) and behaves
like the default path. An error caught by a `pcall` inside user Init code and not rethrown does
not roll back the tree. Tick faults, including the first synchronous Tick of an Auto tree, do
not trigger bootstrap rollback. Check `tree.fault` before using a newly mounted tree even when
`err` is nil.

### 3.7 SpokeRuntime

`SpokeRuntime` is a module-level singleton used by Auto trees and Reactive notifications. Its
stable deep-require operation is:

```lua
SpokeRuntime.batch(fn)
```

Nested batches increment a hold count. Pending Auto trees cannot start flushing until the outer
batch returns; the outer release then drains them. The callback's error is re-raised after the
hold is released.

Auto trees are ordered by lower flush layer first, then by monotonically increasing spawn
timestamp. A higher-priority tree can flush nested inside a lower-priority tree. A newly spawned
tree of an equal or higher priority receives a scoped creation boost and may flush nested only
while the creating frame is active. Equal-layer trees do not recursively nest one another.

The runtime keeps a module-level virtual frame stack for `Init`, `Tick`, `Dock`, and `Bootstrap`
frames. A frame handle can register an action to run when that frame is popped. A
`SpokeException` stores a snapshot of the stack at the fault point.

The runtime guard permits at most 100 scheduling-order oscillation passes. When exceeded, it logs
the condition, clears pending Auto trees, and returns control to the host. It must not loop
forever.

The Ticker loop guard described in section 3.5 applies to every SpokeTree as well as custom
nested tickers. When exceeded it faults/stops the tree and logs the error. Host-driven Manual
ticks start with a fresh count, as does each separate run that drains a ticker's pending queue.

Manual and Auto trees may coexist. A Manual flush does not change the tree ordering rules and
may cause pending Auto work to drain as the runtime regains control, matching upstream mixed-mode
behavior.

### 3.8 Dock

`Dock` is an Epoch with a dynamic keyed child collection:

```lua
Dock.new()
Dock.new(name)
dock:call(key, epoch) -> epoch
dock:drop(key)
dock:effect(key, block [, triggers]) -> effect
dock:effect(key, name, block [, triggers]) -> effect
```

Dock keys are strings, matching Export/Import keys. `call` and `drop` are valid outside an Init
or Tick builder window. `effect` is the port of upstream `DockExtensions.Dock.Effect`: it
attaches a keyed `Effect` whose lifetime follows the Dock slot. Argument shapes match
`EffectBuilder:effect` (optional leading name; trailing triggers as varargs or one array);
calling under an existing key detaches the previous effect first.

Calling an existing key first detaches the old child, then attaches the new child. Dropping a
nil key, an empty-string key, or a missing key is a no-op; dropping any other non-string key
raises the same `Dock keys must be non-empty strings` error as `call`. A child is attached
immediately, owns its own lifecycle, and becomes a
structural descendant of the Dock. Dock children tick in attach order; detachment is in reverse
attach order. A call made while the Dock is detaching raises.

Dropped slots may remain as tombstones. Once the slot count exceeds 255 and at least half of the
slots are reclaimable, the Dock compacts and reindexes live children. Reindexing refreshes the
packed coordinates of the whole moved subtree, including nested Docks.

Each packed coordinate layer has 256 slots, indexed `0..255` (`PackedTreeCoords.MAX_INDEX == 255`).
The 257th direct child slot and beyond use `INVALID` coordinates. Comparisons involving an
`INVALID` cursor walk the parent chain and preserve ordering. An `INVALID` cursor also disables
the Ticker's sorted-queue shortcut until its queue drains. Compaction can restore packed
coordinates when the new indices and the path fit the width and depth limits (§4.1).

A `Dock` logs one `[WARN]` message when an append first exceeds 256 slots, including tombstones.
The message names the Dock and reports the slot and live-child counts. The Dock captures the
nearest lexical `logger` at Init and uses `logger.log`. If there is no `log` method, it uses the
default logger. Logging errors do not fault the tree. After compaction or dropping all keys
reduces the slot count to 256 or less, the next overflow can log again.

## 4. Runtime Support Modules

These modules are not required from the facade, but their behavior is part of the implementation
contract where the runtime uses them.

### 4.1 PackedTreeCoords

`PackedTreeCoords` is an immutable value object:

```lua
PackedTreeCoords.new(hi, lo, depth)
PackedTreeCoords.ROOT
PackedTreeCoords.INVALID
coord:is_valid() -> boolean
coord:extend(index) -> coord
coord:compare_to(other) -> -1, 0, 1
```

It simulates the upstream 128-bit coordinate as two Lua 5.4 integers and a depth byte:

- 16 layers;
- 8 bits per layer;
- valid indices `0..255`;
- `MAX_INDEX == 255` and `MAX_DEPTH == 16`;
- `ROOT` is `{ hi = 0, lo = 0, depth = 0 }`;
- `INVALID` has `depth == 255` and absorbs further `extend` calls.

Indices are packed most-significant-byte first. Comparison is unsigned `hi`, then unsigned `lo`,
then depth. All `hi` and `lo` comparison must use `math.ult`, not signed `<`. The depth tie-break
places a coordinate prefix before its descendants.

Epoch comparison uses the packed `tick_cursor` when both cursors are valid. If either cursor is
Invalid, it walks the parent chain using full integer `coord_index`, `tick_index`, and `depth`
values. This fallback preserves order for trees deeper than 16 levels or wider than 256 slots.
The final tick component is `tick_index`, including `-1` while Init is incomplete.

Coordinates are generated when an epoch attaches. At the end of Init, `tick_index` is set to the
attachment count and `tick_cursor` becomes `coords:extend(tick_index)`. Init-attached children
therefore sort before their parent's Tick cursor; Tick-attached children sort after the parent.
Ordinary child indices are attachment-list positions, so `Cleanup`, `Handle`, `Use`, `Call`, and
`Export` records all consume positions.

### 4.2 Heap

The internal minimum heap has this interface:

```lua
Heap.new(compare_fn)
heap:count() -> integer
heap:insert(value)
heap:peek_min() -> value_or_error
heap:remove_min() -> value_or_error
```

Empty `peek_min` and `remove_min` calls raise. The heap must return values in comparator order.

### 4.3 SpokeHandle

`SpokeHandle` is an opaque table returned by subscriptions and accepted by `use`:

```lua
handle:dispose()
```

Disposing a default/no-op handle is safe. The subscription implementation must make repeated
disposal harmless. A test-only/internal factory may be provided as
`SpokeHandle.of(id, on_dispose)`; callers do not construct handles as part of the normal API.

### 4.4 Faults and logging

`SpokeException` is the runtime fault wrapper. It contains the original cause, a message, and a
copy of the virtual frame stack. Its string form includes the frame/tree trace and cause.

User code errors in Epoch Init or Tick are wrapped once. Faulted epochs stop requesting ticks.
The fault propagates through ticker boundaries until a custom ticker catches it or the SpokeTree
boundary catches it. The tree boundary marks the tree faulted, logs, and stops the current flush.

The final runtime boundary uses `xpcall` and does not rethrow into the host. `SpokeError.log` is a
module-level replaceable function. Its default writes a message and traceback with `print` or
the equivalent console operation. `SpokeError.default_logger` provides `log(message)` and
`error(message)`; a tree service named `logger` may override it.

Cleanup/dispose errors and Trigger subscriber errors are logged and swallowed so sibling cleanup
or subscribers still run. They do not automatically fault a tree.

### 4.5 Introspection and allocation helpers

Upstream's `ReadOnlyList` and `SpokePool` are **not ported**. `SpokeIntrospect` is ported
(`common.packages.spoke.runtime.spoke_introspect`): it exposes `get_children(epoch, store)`,
`get_parent(epoch)`, `stack_trace(frames)`, and `tree_trace(frames)`; `frame_trace` is kept as a
compatibility alias of `stack_trace`. `stack_trace` renders 0-based, right-aligned numbered frame
lines; `tree_trace` emits both trace headers plus a four-space-indented tree, labels frame epochs
with their frame indices and faulted epochs with `[Faulted: ...]`, and replaces trees over 50
nodes with `(tree too large to display - N nodes)`. The rendering is used by `Builder:log`'s
structural log nodes and `SpokeException:__tostring`. The underlying hooks exist on every epoch as
`_get_children(store)` and `_get_parent()`; `SpokeRuntime.snapshot_frames()` gives the frame
snapshot. Pooling is optional until a concrete performance requirement exists (ADR 0003). If
pooling is ever revisited, the known hottest allocation points are: the per-tick
`LambdaEpoch` subtree rebuilt when an Effect block returns a signal; `SpokeHandle` tables (one
per subscribe/use); the per-tick builder tables (`EffectBuilder`/`MemoBuilder`/`Epoch.Builder`/
`TickContext`); Epoch attachment records; and `Trigger`'s dispatch list. Core objects (Epoch,
State, Trigger) should not be pooled — upstream does not pool them either.

## 5. Reactive Model

### 5.1 Trigger

```lua
Trigger.new([name])
trigger:subscribe(fn) -> handle
trigger:unsubscribe(fn)
trigger:invoke([payload])
```

Subscriptions retain subscription order. The same function may be subscribed more than once;
`unsubscribe(fn)` removes matching subscriptions, while a handle removes its own subscription.

Unsubscription tombstones a slot and compaction is deferred. A dispatch copies the subscriber
set at dispatch start:

- a subscriber added during dispatch is not called for that event;
- a subscriber removed during dispatch is still called for that dispatch snapshot;
- it is not called by later queued events;
- re-entrant `invoke` calls are queued FIFO and dispatched after the current event.

Each subscriber is isolated with an error boundary. One subscriber error is logged and does not
prevent later subscribers from running. Every `invoke` wraps notification and state mutations in
`SpokeRuntime.batch`, so dependent computations observe the settled result after all subscribers
finish rather than an intermediate state.

### 5.2 State

```lua
State.new([initial [, equals]])
State.new(name, initial [, equals])
state:now() -> value
state:set(value)
state:update(fn)
state:subscribe(fn) -> handle
state:unsubscribe(fn)
```

`set` notifies only when the new value is unequal to the current value. The default equality is
Lua `==` (the inverse of `~=`), so tables compare by identity and are not deep-compared. A
caller may provide `equals(old_value, new_value) -> boolean` for a state that needs structural or
domain-specific equality. `update(fn)` calls `fn(current)` and passes the result to `set`; a nil
updater is a no-op.

The initial value is installed without notifying. For a named State with a nil initial value,
pass both `name` and `nil`; a single string argument is treated as the initial value.

### 5.3 Computation and dependency tracking

`Computation` is the internal Epoch base for `Effect`, `Reaction`, `Memo`, and `Phase`.
It accepts a sequence of static triggers. Static subscriptions are established during Init and
live for the computation's lifetime.

Dynamic signal dependencies are declared by `builder:d(signal)`. The dependency tracker matches
dynamic subscriptions by read slot, in read order:

- a first read at a slot creates a subscription;
- a different signal at the slot unsubscribes the old signal and subscribes the new one;
- slots beyond the current run are unsubscribed;
- reading the same signal twice creates two slots but still schedules one coalesced tick per
  change;
- a dependency callback is active only while its slot was read in the current run;
- a trigger fired before a later slot is re-established in a rerun is stale and does not create a
  redundant rerun.

Dynamic tracking begins before a computation block and ends in a `finally`-equivalent cleanup,
even when the block raises.

### 5.4 EffectBuilder

An effect block receives an `EffectBuilder` with:

```lua
s:d(signal) -> signal:now()
s:subscribe(trigger, fn) -> handle
s:use(resource) -> resource
s:call(epoch) -> epoch
s:export(key, value) -> value
s:import(key) -> value_or_error
s:try_import(key) -> found, value
s:on_cleanup(fn)
s:log(message)
s:memo(selector [, triggers]) -> memo_signal
s:effect(block [, triggers]) -> effect
s:reaction(block [, triggers]) -> reaction
s:phase(mount_when, block [, triggers]) -> phase
s:dock([name]) -> dock
```

The builder delegates the full Epoch attachment contract. `subscribe` subscribes and owns the
returned handle for the current effect run. Child effects, memos, reactions, phases, and Docks
are attached children and therefore are rebuilt and cleaned up with their owning block.

The same `(block [, triggers])` / `(name, block [, triggers])` shapes apply to `Dock:effect`
(§3.8), the port of upstream `DockExtensions`.

The builder is sealed outside the active block. Asynchronous code that needs to attach keyed
children must capture a Dock during the valid window and call `dock:call` later.

`MemoBuilder` is intentionally narrower and matches upstream: it provides `d(signal)` and
`on_cleanup(fn)` only. A Memo is intended to be a pure derived value, not an attachment-building
scope.

### 5.5 Effect

```lua
Effect.new(block [, triggers])
Effect.new(name, block [, triggers])
```

An Effect runs once on mount and again whenever a static or dynamic dependency schedules it. On
each rerun it first rolls back all attachments created by the previous run, then executes the
block and rebinds dynamic dependencies. Cleanup runs before the new block.

Lua has no generic `Effect<T>` type. The single `Effect` module supports both upstream forms:

- a block returning nil is a side-effect Effect;
- a block returning a signal is a signal-producing Effect. The Effect mirrors that signal's
  current value through `now`, `subscribe`, and `unsubscribe`, and resets its output to nil when
  a rerun returns no signal. The old returned signal subscription is cleaned up on rerun.

The signal-producing form may attach nested effects and memos before returning its signal,
preserving the composability of upstream `Effect<T>`.

### 5.6 Reaction

```lua
Reaction.new(block [, triggers])
Reaction.new(name, block [, triggers])
```

Reaction is an Effect with initial auto-arm disabled. Its static subscriptions are installed at
mount, but its block does not run until a trigger schedules its first Tick. After that it follows
normal Effect cleanup and rerun semantics.

> **Warning: a Reaction with only dynamic `s:d` reads and no static trigger never runs.**
> Reaction skips its initial Tick by default. `tree:flush()` on a Manual tree does not force an
> unarmed Reaction to run. Dynamic subscriptions are registered only when the block runs, so a
> Reaction with no static trigger that only reads `s:d(signal)` never executes its block and never
> registers those subscriptions. On an Auto tree its block runs 0 times after `SpokeTree.spawn`;
> on a Manual tree any number of `tree:flush()` calls also leave it unrun, and later changes to
> `signal` do not wake it.

For a pure dynamic `s:d` side-effect listener, use an `Effect` (§5.5) instead. An Effect runs its
block on mount (synchronously during `SpokeTree.spawn` on an Auto tree, or on the first `tree:flush()`
on a Manual tree) and re-runs when a tracked `s:d` signal changes. To keep `Reaction` semantics and
establish dynamic dependencies, pass a static boot `Trigger` (for example `s:reaction(block,
boot_trigger)` or `s:reaction(name, block, boot_trigger)` per §5.4) and call `boot_trigger:invoke()`
after the Reaction is mounted. On an Auto tree, `invoke` runs the first block synchronously. On a
Manual tree, flush once after `SpokeTree.spawn_manual` to mount the parent and Reaction, then call
`boot_trigger:invoke()`, and run the block on the next `tree:flush()`. After that first run, `s:d`
tracks dynamic dependency changes normally.

### 5.7 Memo

```lua
Memo.new(selector [, triggers])
Memo.new(name, selector [, triggers])
memo:now() -> value
memo:subscribe(fn) -> handle
memo:unsubscribe(fn)
```

The selector receives a MemoBuilder, returns a raw Lua value, and runs once on mount and again
when dependencies change. The result is stored in an internal State, so equal recomputed values
do not notify downstream subscribers. Memo cleanup runs before recomputation. Memos obey the same
tree-coordinate ordering as Effects and do not have a separate scheduler.

### 5.8 Phase

```lua
Phase.new(mount_when, block [, triggers])
Phase.new(name, mount_when, block [, triggers])
```

`mount_when` is a boolean signal. It is always a static dependency, in addition to any explicit
triggers. The block runs only while `mount_when:now()` is true. When the signal becomes false,
the phase reruns, cleans up its previous block, and leaves no mounted block. Additional triggers
may still schedule the Phase while false, but the block remains unmounted. When true again, the
block mounts fresh. Dynamic dependencies read by the block are removed while the phase is false.

## 6. Ordering and Error Scenarios

The following scenarios are normative:

1. A child called during Init attaches and runs Init immediately, before the parent Init callback
   continues.
2. A child called during Tick is appended after Init attachments and is rebuilt/removed with that
   Tick pass.
3. If sibling epochs request ticks in scrambled order, the nearest Ticker always ticks the lowest
   current tree coordinate first.
4. An Init-attached child is ordered before its parent's Tick cursor, so it ticks before the parent.
5. A parent rerun cleans its children in reverse attach order before rebuilding them.
6. A Trigger subscriber that invokes the same Trigger queues the second event rather than
   recursing through the subscriber list.
7. A subscriber that throws does not suppress later subscribers.
8. An Effect that writes a State it reads may schedule itself repeatedly until the values
   converge. Ticker guards detect execution-order regression — a pass whose minimum pending
   coordinate is *lower* than the previous pass — and retriggering the same non-Ticker epoch.
   The Ticker faults after 1000 such passes by default; the cross-tree runtime guard logs and
   clears pending Auto trees after 100. A single computation re-exciting itself (e.g. one Effect reading and writing the same
   State forever) is therefore caught. Separate host entries and runs that drain the queue start
   with a fresh Ticker count, so legitimate long-running or manually stepped work is preserved.
9. A faulted epoch cannot be re-armed. A custom Ticker may catch a `SpokeException` and pause or
   otherwise contain it; an uncaught fault reaches the tree boundary.
10. Disposing from inside an active Tick is deferred until the active frame completes.

## 7. Intentional Deviations from Upstream C#

| Area | Upstream | spoke contract | Reason |
| --- | --- | --- | --- |
| Types | Generic classes, interfaces, delegates | Duck-typed Lua tables and callbacks | Lua 5.4 has no C# type parameters or overloads |
| Names | PascalCase methods/properties | PascalCase type tables, snake_case methods | Repository Lua convention; behavior is unchanged |
| Modules | C# namespaces/projects | Root-relative `common.packages.spoke.*` modules and a facade | Test and host loading are simple and deterministic |
| Export/Import | Type identity keys | Non-empty string keys | Lua has no equivalent runtime generic type identity |
| Dock keys | Any object key | String keys | Align dynamic ownership with Export/Import and the map decision |
| State equality | `EqualityComparer<T>.Default` | `==` by default, optional caller-supplied `equals` | Lua tables need an explicit domain equality policy |
| Handles | Zero-GC value struct | Opaque Lua table with `dispose` | Lua has no value structs; lifecycle behavior remains the same |
| Packed coordinates | Two `ulong`s plus byte | Two Lua integers plus depth table | Preserves the full 128-bit capacity using Lua 5.4 bit operations |
| Auto integration | Synchronous runtime scheduling | Same synchronous scheduling, no host callback | Preserves upstream ordering and keeps the core host-independent |
| Signal Effect generic | `Effect<T>` separate from `Effect` | One `Effect` table with optional signal-producing result | Lua does not need a generic type split |
| Memo/State initial value | `default(T)` (e.g. `false` for `bool`); first computed `default` compares equal and does **not** notify | `nil` initial value; first computed value is a `nil -> value` transition and **does** notify once | `nil` is the natural Lua "no value yet" placeholder; downstream sees at most one extra no-op rerun |
| Services export order | Dictionary/IEnumerable enumeration order | Service keys are sorted lexicographically in `Epoch:_attach` before export | Lua tables have unique keys but no stable enumeration order; duplicates are impossible, so the difference is usually unobservable, but it is recorded explicitly |
| Error swallowing | Handle.Dispose in Kind.Handle runs without try/catch and logger exceptions fault the owning epoch | `Epoch:_detach_from` pcall-wraps cleanup, call, use, and handle teardown; `Builder:log` pcall-wraps logger calls on both the service and default paths | Deliberately more defensive: cleanup and logging errors must not crash or fault a tree; silent deviation is recorded |
| Manifest | No requirement in upstream Spoke | No `mutate4lua-manifest` block | Explicit map decision; repository tooling does not require it |

The default host integration is an Auto tree per panel / entity / manager: host event
callbacks mutate states and the runtime flushes synchronously before the callback returns,
matching upstream practice (ADR 0004). Manual trees with a host-driven frame cadence are a
userland recipe reserved for high-frequency write coalescing, spread-out heavy computation,
and step debugging:

```lua
local tree = SpokeTree.spawn_manual(root)
tree:flush()  -- Manual trees need one initial flush to finish mounting
-- Drive a Manual tree from RunService.Heartbeat:
tree:flush()
```

See `docs/integration-best-practices.md` for the full patterns. The core must not register
host callbacks (for SE, e.g. `RunService.Heartbeat`), create host timers, or read host globals.

## 8. Acceptance and Test Mapping

Every implementation ticket must add busted specs under the mirrored `tests/` tree and keep
this command passing:

```powershell
busted
```

The test suite must port the relevant upstream tests, including the following minimum groups:

- Epoch: synchronous Init, deferred Tick, coalesced RequestTick, rollback, reverse cleanup,
  lexical string-key imports, services, captured-builder errors, and fault wrapping.
- Coordinates: DFS order, hi/lo seam, unsigned high-bit comparison, 16-layer capacity, Invalid,
  depth and width fallback, and Dock reindexing.
- Ticker/Tree: minimum pending coordinate under chaotic scheduling (ticker_spec.lua, #40),
  pause/resume, manual one-step versus flush, auto inline flush, re-entrancy rejection, tree and
  runtime oscillation guards, nested trees, and disposal deferral.
- Dock: attach/drop/replace, missing-key no-op, self-drop, reverse teardown, churn over 255 slots,
  nested Dock coordinate refresh, and call-while-detaching rejection.
- Trigger/State: payload/no-payload subscribers, handle and callback unsubscription, snapshot
  dispatch, tombstones, FIFO re-entry, subscriber error isolation, equality suppression, and
  batched notifications (trigger_spec.lua, #38).
- Computation/Reactive: static and dynamic dependencies, changed read order, stale dependency
  suppression, duplicate reads, Effect cleanup, Reaction initial skip, Memo propagation and
  equality suppression, signal-producing Effect, and Phase mount/unmount behavior.

The two §8 groups flagged as gaps in #32 are now covered: batched notifications (#38) and
minimum pending coordinate under chaotic scheduling (#40), in the files named above.

Tests must run with ordinary Lua 5.4 and busted only. They must not require host globals, the
host runtime, or the upstream C# project at test runtime.

## 9. Source Authority

The primary behavior sources are the upstream repository
<https://github.com/Adam4lexander/Spoke>, specifically `Spoke.Runtime/`, `Spoke.Reactive/`, their `Docs/Core/` pages, and `Tests~/`. Local decisions that supersede an upstream integration assumption are recorded in:

- `CONTEXT.md` for domain vocabulary;
- `docs/adr/0001-tree-coords-128bit-simulation.md` for coordinate representation;
- `docs/adr/0002-auto-mode-synchronous-flush.md` for host-independent Auto mode;
- `docs/adr/0004-auto-first-integration-paradigm.md` for the host integration paradigm;
- `docs/research/packed-tree-coords-facts.md` for extracted coordinate/runtime invariants;
- the Wayfinder map and its closed decision tickets for scope and API choices.
