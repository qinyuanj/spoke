# spoke test-porting coverage audit (vs upstream Spoke Tests~)

Suite: `busted` ran **307 successes, 0 failures, 0 errors, 0 pending** and `busted --run=sandbox` ran **6 successes, 0 failures, 0 errors** (Lua 5.4).
Upstream (v1.3.2): 149 `[Test]` methods in 17 files (48 ReactiveTests + 101 RuntimeTests).

## 1. Coverage table (counts per group)

| Upstream group | # | Lua counterpart file(s) | Ported | Gaps |
|---|---|---|---|---|
| EffectTests | 17 | effect_spec.lua, computation_spec.lua, effect_builder_spec.lua | 17/17 | nested `s:memo` signal-Effect composition covered |
| MemoTests | 5 | memo_spec.lua | 5/5 | |
| PhaseTests | 3 | phase_spec.lua | 3/3 | |
| ReactionTests | 2 | reaction_spec.lua | 2/2 | |
| StateTests | 7 | state_spec.lua | 7/7 | |
| TriggerTests | 14 | trigger_spec.lua | 14/14 | includes dispatch list non-retention + FIFO cursor drain |
| DockTests | 13 | dock_spec.lua | 13/13 | faithful; churn is deterministic upstream |
| EpochTests | 17 | epoch_spec.lua | 17/17 | includes deferred detach vs request_tick guard |
| FaultTests | 5 | epoch_spec.lua + spoke_tree_spec.lua | 5/5 | |
| HeapTests | 5 | heap_spec.lua | 5/5 | PeekMin count + deterministic random-insert stress ported |
| PackedTreeCoordsTests | 7 | packed_tree_coords_spec.lua | 7/7 | +3 Lua-specific bit-budget tests |
| ReadOnlyListTests | 16 | (no Lua module exists) | 0/16 | intentionally unported (spec §4.5) |
| SpokeHandleTests | 4 | epoch_spec.lua | 2/4 | equality/hashcode unported (Lua handle uses table identity, spec §7) |
| SpokePoolTests | 3 | (no SpokePool in Lua) | 0/3 | intentionally unported (ADR 0003) |
| SpokeRuntimeTests | 7 | spoke_runtime_spec.lua, spoke_tree_spec.lua | 7/7 | |
| SpokeTreeTests | 12 | spoke_tree_spec.lua | 12/12 | includes 3-level subtree reverse dispose + loop-guard cases |
| TickerTests | 12 | ticker_spec.lua | 12/12 | includes v1.3.2 Ticker loop-guard suite |

Totals: **128 full matches, 0 partial, 21 intentionally unported** (of 149).

## 2. Intentionally unported upstream tests (21) with rationale

ReadOnlyListTests (16, ReadOnlyListTests.cs:11-121): .NET versioned read-only list wrapper used by State dedup. Not ported (spec §4.5); Lua State accepts a caller-supplied `equals` comparator directly.
SpokePoolTests (3, SpokePoolTests.cs:10-34): generic object pool for internal temporary lists. Not ported (ADR 0003).
SpokeHandleTests (2, SpokeHandleTests.cs:24,34): struct value equality and hashcode. Lua SpokeHandle is a reference-typed table without `__eq` (spec §7).

## 3. Partial coverage (0)

All three former partial items (`EffectT_ComposesInnerReactives` via `s:memo`, `HeapTests.PeekMin_DoesNotRemove`, and `SpokeTreeTests.Dispose_DetachesEntireSubtree`) plus `HeapTests.Stress_RandomInserts_RemoveMinIsSorted` are now covered directly.

## 4. Weakened assertions

Previously flagged high/med gaps that have since been closed: trigger no-intermediate-observation (#38, trigger_spec.lua), Epoch already-attached / ancestor-walk / dispose-throw (#41, epoch_spec.lua), Ticker scrambled re-arm beyond packed depth (#40, ticker_spec.lua), and the three weak SpokeRuntime scheduling scenarios (#46, spoke_runtime_spec.lua). Remaining judgement calls:

- [low] Exception-type checks dropped: dock_spec.lua (SpokeException type), heap_spec.lua (InvalidOperationException), effect_spec.lua (InvalidOperationException) - all bare assertError/assertFalse.
- [low] epoch_spec.lua RequestTick coalescing counts scheduler._schedule calls, not tick executions.
- [low] epoch_spec.lua tick rollback: 2 ticks + detach vs upstream 3 ticks + Dispose (same semantics, fewer iterations).
- [low] ticker_spec.lua pause test skips the "ticker fires once more to process pending, then pauses" and "paused ignores requests" phases.
- [low] ticker_spec.lua fault-boundary test does not assert boundary fault nil (upstream asserts boundary.Fault null).
- [low] ticker width check asserts count + endpoints, not the full 300-sequence (a mid-sequence swap would pass).
- [low] trigger_spec.lua mass-unsubscribe disposes 901 vs upstream 900 subs (off-by-one, cosmetic; assertions identical).

No count-instead-of-order weakening exists anywhere: all ordered-log asserts use assert.are.same(log, {...}) (positional), matching CollectionAssert.AreEqual (verified at effect_spec.lua; dock_spec.lua; epoch_spec.lua; memo_spec.lua).

## 5. New Lua coverage (no upstream counterpart) - brief

- reactive: computation_spec.lua white-box DependencyTracker slot tests (first-read subscribes, slot swap, stale-slot suppression, duplicate reads take 2 slots, dispose drops subs); effect_builder_spec.lua full DSL surface plus service/default logger paths and protected log emission (#35/#45); signal-effect lifecycle (mirror, reset-to-nil drops subscription, selector-flip unsubscribes - stronger than upstream); memo named/static-trigger/subscribe constructors; phase spawn-when-gate-true + dynamic-deps-removed-while-unmounted; reaction dynamic-deps-after-first-fire + cleanup ordering; state constructor forms, custom equals, dispatch-set semantics, re-entrant set queuing; trigger tombstone compaction and batched-mutation observation (#38).
- runtime: lambda_epoch_spec.lua (no upstream test file exists for LambdaEpoch); spoke_introspect_spec.lua (#45: numbered frame lines, headers, frame-index labels, fault suffix, 50-node truncation); epoch extras (sealed builders, detach deferral during init/tick, coordinate generation + depth/width fallback, exported-nil vs missing, extension ctor name); coords extras (constants match upstream bit budget, value-semantic extend, unsigned high-bit compare); tree extras (auto-fault recording, frame snapshot structure, 1001-epoch flush, drive-mode separation); ticker extras (on_tick sealed after bootstrap, builder sealed during child init); SpokeRuntime eager-scheduling mutation guard (#46).
- sanity_spec.lua (2) and init_spec.lua (3 facade-surface tests).

## 6. spec.md section 8 minimum groups - verdict

Section 8 (docs/spec.md) minimum groups are all covered by current tests: Epoch OK, Coordinates OK (incl. unsigned high-bit + depth/width fallback), Ticker/Tree OK (minimum pending coordinate fuzz under chaotic scheduling, #40), Dock OK (churn over 255 slots and nested reindexing), Trigger/State OK (batched notifications observation, #38), Computation/Reactive OK.
The two §8 gaps flagged in #32 are closed: #38 covers batched notifications and #40 covers minimum pending coordinate under chaotic scheduling. #46 closes the last SpokeRuntime gap by aligning the spawn_eager scenarios with upstream and mutation-verifying eager layer priority. ReadOnlyList/SpokePool/SpokeHandle-equality are not section-8 requirements and remain the largest upstream-only gaps.

## 7. Notable structural gaps

- No tests/runtime/read_only_list_spec.lua, spoke_pool_spec.lua, or fault_spec.lua (fault coverage is scattered across epoch_spec.lua + spoke_tree_spec.lua and is complete).
- spawn_eager is fully covered: all four upstream eager-related SpokeRuntimeTests are ported to spoke_runtime_spec.lua, including the mutation verification that changing `spawn_eager` flush layer from -1 to 0 makes the eager tests fail.
- spoke_runtime_spec.lua and spoke_introspect_spec.lua now exist (added by #39/#46 and #45 respectively).
- `examples/` and `tests/examples/` are deliberately absent from the library distribution (ADR 0007).
