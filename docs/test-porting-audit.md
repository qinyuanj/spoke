# spoke test-porting coverage audit (vs upstream Spoke Tests~)

Suite: `.toolcache/luarocks/bin/busted` ran **263 successes, 0 failures, 0 errors, 0 pending** (Lua 5.4).
Upstream: 142 [Test] methods in 17 files (48 ReactiveTests + 94 RuntimeTests). Lua: 263 specs after
library-only repository trimming removed the example suites.

> Historical snapshot taken before upstream v1.3.2; these counts are not the current suite inventory.

## 1. Coverage table (counts per group)

| Upstream group | # | Lua counterpart file(s) | Ported | Gaps |
|---|---|---|---|---|
| EffectTests | 17 | effect_spec.lua(23), computation_spec.lua(18), effect_builder_spec.lua(18) | 16 full + 1 partial | EffectT_Composes uses State+child-effects, never s:memo |
| MemoTests | 5 | memo_spec.lua(13) | 5/5 | via Computation stand-in TestEffect (memo_spec.lua) |
| PhaseTests | 3 | phase_spec.lua(8) | 3/3 | |
| ReactionTests | 2 | reaction_spec.lua(11) | 2/2 | |
| StateTests | 7 | state_spec.lua(26) | 7/7 | |
| TriggerTests | 14 | trigger_spec.lua(19) | 14/14 | #38 closed the former TriggerInvoke_BatchesStateMutations gap |
| DockTests | 13 | dock_spec.lua(21) | 13/13 | faithful; churn is deterministic upstream (no RNG) |
| EpochTests | 17 | epoch_spec.lua(31) | 17/17 | #41 closed the already-attached / ancestor-walk / dispose-throw partials |
| FaultTests | 5 | epoch_spec.lua + spoke_tree_spec.lua | 5/5 | |
| HeapTests | 5 | heap_spec.lua(2) | 3 full + 1 partial + 1 unported | Stress_RandomInserts unported; PeekMin transitive |
| PackedTreeCoordsTests | 7 | packed_tree_coords_spec.lua(10) | 7/7 | +3 new tests |
| ReadOnlyListTests | 16 | (no Lua module exists) | 0/16 | entire group unported |
| SpokeHandleTests | 4 | epoch_spec.lua | 2/4 | equality/hashcode unported (Lua handle has no __eq) |
| SpokePoolTests | 3 | (no SpokePool in Lua) | 0/3 | entire group unported |
| SpokeRuntimeTests | 7 | spoke_runtime_spec.lua(5), spoke_tree_spec.lua(20) | 7/7 | #46 re-aligned the three weak spawn_eager/boost scenarios and mutation-verified eager layer priority |
| SpokeTreeTests | 10 | spoke_tree_spec.lua(20) | 9 full + 1 partial | Dispose_DetachesEntireSubtree (only epoch/dock-level equivalents) |
| TickerTests | 7 | ticker_spec.lua(10) | 7/7 | #40 closed chaotic-scheduling and scrambled re-arm gaps |

Totals: **117 full matches, 3 partial, 22 fully unported** (of 142).

## 2. Unported upstream tests (22) with behavior

HeapTests (1): Stress_RandomInserts_RemoveMinIsSorted (HeapTests.cs:44) - random-insert stress; heap_spec.lua only covers deterministic insert/peek/empty-throw paths.
ReadOnlyListTests (16, ReadOnlyListTests.cs:11-121): .NET versioned read-only list wrapper used by State dedup. Count/indexer, enumeration, null-list (count 0 / empty enum / indexer throws), Contains, ToList (copy + storeIn reuse), versioned equality (same list+version equal; same list diff version not; different lists same contents not; default==default), EqualityComparer, hashcode. No Lua module or test exists - the concept was not ported (Lua State dedups by value equality).
SpokePoolTests (3, SpokePoolTests.cs:10-34): generic object pool - Get returns new when empty; Return then Get returns same instance; Return invokes reset action and clears contents. No Lua equivalent in the trimmed library; the game-level entity pool tests were removed with the examples.
SpokeHandleTests (2): Equals_AndHashCode_AreConsistent + Equals_DifferentId_AreNotEqual (SpokeHandleTests.cs:24,34) - same-id handles equal with equal hashcode; different-id unequal. Lua SpokeHandle (common/packages/spoke/runtime/spoke_handle.lua) has no __eq metamethod.

## 3. Partial coverage (3)

- EffectT_ComposesInnerReactives_AndExposesDerivedSignal -> signal_effect_can_attach_nested_children_before_returning_signal (effect_spec.lua): asserts same values 3->11 but via State + 2 child effects; the s:memo composition path (effect_builder.lua exposes memo) is never exercised.
- HeapTests.PeekMin_DoesNotRemove: only transitive inside heap_spec.lua; no post-peek count assertion.
- SpokeTreeTests.Dispose_DetachesEntireSubtree (SpokeTreeTests.cs:84): no 3-level tree dispose cleanup-order test; equivalent ordering covered at epoch and dock level.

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
