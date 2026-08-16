# spoke-lua test-porting coverage audit (vs upstream Spoke Tests~)

Suite: ./run-tests.sh ran **443 tests, 443 successes, 0 failures, OK, exit 0** (Lua 5.4, ~11.7s).
Upstream: 142 [Test] methods in 17 files (48 ReactiveTests + 94 RuntimeTests). Lua: 443 tests (127 reactive + 74 runtime + 5 sanity/init + 237 examples/base_defence).

## 1. Coverage table (counts per group)

| Upstream group | # | Lua counterpart file(s) | Ported | Gaps |
|---|---|---|---|---|
| EffectTests | 17 | effect_test.lua(20), computation_test.lua(18), effect_builder_test.lua(15) | 16 full + 1 partial | EffectT_Composes uses State+child-effects, never s:memo |
| MemoTests | 5 | memo_test.lua(12) | 5/5 | via Computation stand-in TestEffect (memo_test.lua:11-22) |
| PhaseTests | 3 | phase_test.lua(8) | 3/3 | |
| ReactionTests | 2 | reaction_test.lua(11) | 2/2 | |
| StateTests | 7 | state_test.lua(26) | 7/7 | |
| TriggerTests | 14 | trigger_test.lua(17) | 13 full + 1 unported | TriggerInvoke_BatchesStateMutations |
| DockTests | 13 | dock_test.lua(13) | 13/13 | faithful; churn is deterministic upstream (no RNG) |
| EpochTests | 17 | epoch_test.lua(27) | 14 full + 3 partial | already-attached, ancestor-walk, dispose-throw |
| FaultTests | 5 | epoch_test.lua + spoke_tree_test.lua | 5/5 | |
| HeapTests | 5 | heap_test.lua(2) | 3 full + 1 partial + 1 unported | Stress_RandomInserts unported; PeekMin transitive |
| PackedTreeCoordsTests | 7 | packed_tree_coords_test.lua(10) | 7/7 | +3 new tests |
| ReadOnlyListTests | 16 | (no Lua module exists) | 0/16 | entire group unported |
| SpokeHandleTests | 4 | epoch_test.lua | 2/4 | equality/hashcode unported (Lua handle has no __eq) |
| SpokePoolTests | 3 | (no SpokePool in Lua) | 0/3 | entire group unported |
| SpokeRuntimeTests | 7 | spoke_tree_test.lua(11), ticker_test.lua(7) | 2/7 | 5 unported incl. ALL spawn_eager tests (spawn_eager exists at src/spoke/runtime/spoke_tree.lua:87, zero tests) |
| SpokeTreeTests | 10 | spoke_tree_test.lua(11) | 9 full + 1 partial | Dispose_DetachesEntireSubtree (only epoch/dock-level equivalents) |
| TickerTests | 7 | ticker_test.lua(7) | 5 full + 1 partial + 1 unported | chaotic-scheduling unported; scrambled re-arm not covered |

Totals: **104 full matches, 7 partial, 29 fully unported** (of 142).

## 2. Unported upstream tests (29) with behavior

ReadOnlyListTests (16, ReadOnlyListTests.cs:11-121): .NET versioned read-only list wrapper used by State dedup. Count/indexer, enumeration, null-list (count 0 / empty enum / indexer throws), Contains, ToList (copy + storeIn reuse), versioned equality (same list+version equal; same list diff version not; different lists same contents not; default==default), EqualityComparer, hashcode. No Lua module or test exists - the concept was not ported (Lua State dedups by value equality).
SpokePoolTests (3, SpokePoolTests.cs:10-34): generic object pool - Get returns new when empty; Return then Get returns same instance; Return invokes reset action and clears contents. No Lua equivalent (tests/examples/base_defence/pool_test.lua is a game-level entity pool, unrelated).
SpokeRuntimeTests (5): Batch_NestedHolds_Stack (SpokeRuntimeTests.cs:30, nested batch holds stack); AutoTrees_OrderedByCreation_WhenSameFlushLayer (:51, same-batch auto trees flush in creation order); SpawnEager_OutranksSpawn_WhenSameBatch (:70); CompareTo_OrdersBySpawnOrder_WhileSpawnedTreeIsBoosted (:89); SpawnEager_EnablesWriteThenRead_ViaNestedFlush (:127, eager nested flush so a default tree reads the fresh derived value). spawn_eager is implemented but has zero test coverage.
TriggerTests (1): TriggerInvoke_BatchesStateMutations_NoIntermediateObservation (TriggerTests.cs:229) - trigger invoke batches subscriber state mutations so a dependent effect observes only the final combined value [0,30], never an intermediate.
TickerTests (1): Ticker_AlwaysTicksLowestPendingCoordFirst_UnderChaoticScheduling (TickerTests.cs:104) - seeded-RNG fuzz: at EVERY TickNext the ticked epoch must equal the min of the pending set; plus 50 scrambled external-request rounds.
SpokeHandleTests (2): Equals_AndHashCode_AreConsistent + Equals_DifferentId_AreNotEqual (SpokeHandleTests.cs:24,34) - same-id handles equal with equal hashcode; different-id unequal. Lua SpokeHandle (src/spoke/runtime/spoke_handle.lua) has no __eq metamethod.

## 3. Partial coverage (7)

- EffectT_ComposesInnerReactives_AndExposesDerivedSignal -> test_signal_effect_can_attach_nested_children_before_returning_signal (effect_test.lua:212): asserts same values 3->11 but via State + 2 child effects; the s:memo composition path (effect_builder.lua:103 exposes memo) is never exercised.
- EpochTests.Call_AlreadyAttachedEpoch_FaultsTheTree -> test_detached_epoch_cannot_be_attached_again (epoch_test.lua:627): only re-attach-after-detach; double-live-parent, tree-fault and wrapped-exception assertions missing.
- EpochTests.Import_WalksUp_ToAncestor -> combined nearest-shadow test (epoch_test.lua:177): resolution always stops at the immediate parent; a deep multi-level walk through an export-less node is never exercised.
- EpochTests.DisposeException_IsSwallowed_AndSubsequentCleanupsStillRun: the throwing resource-dispose branch is unasserted (swallow-and-continue only tested via on_cleanup throw at epoch_test.lua:601 and child-detach throw at :515).
- TickerTests.Ticker_TicksPending_InTreeCoordOrder_BeyondPackedDepth (TickerTests.cs:54): Lua depth half (ticker_test.lua:170) covers the initial ordered drain but not the scrambled re-arm phase.
- HeapTests.PeekMin_DoesNotRemove: only transitive inside heap_test.lua:16-17; no post-peek count assertion.
- SpokeTreeTests.Dispose_DetachesEntireSubtree (SpokeTreeTests.cs:84): no 3-level tree dispose cleanup-order test; equivalent ordering covered at epoch (epoch_test.lua:430) and dock (dock_test.lua:288) level.

## 4. Weakened assertions

- [high] trigger_test.lua:225 test_invoke_wraps_notification_in_spoke_runtime_batch vs TriggerInvoke_BatchesStateMutations_NoIntermediateObservation: asserts only internal SpokeRuntime._hold_count >= 1; the observable no-intermediate-observation property is untested, and the Lua runtime deliberately notifies per change inside batches - state_test.lua:271 asserts {1,2,3} per-change and state_test.lua:255 asserts {1,2}, the opposite semantics. The proxy would pass even if batching were removed entirely.
- [med] epoch_test.lua:627 vs Call_AlreadyAttachedEpoch_FaultsTheTree: different scenario (reuse-after-detach) + no fault/wrapped-exception assert - a runtime that allowed a second live parent would pass.
- [med] epoch_test.lua:177 vs Import_WalksUp_ToAncestor: one-level walk only - an import that only searched the immediate parent passes every Lua test.
- [med] DisposeException path (see 3): a bug in the resource-dispose-throw branch goes undetected.
- [med] ticker_test.lua:170 vs BeyondPackedDepth: re-arm ordering regression undetected.
- [low] Exception-type checks dropped: dock_test.lua:354 (SpokeException type), heap_test.lua:28-33 (InvalidOperationException), effect_test.lua:346 (InvalidOperationException) - all bare assertError/assertFalse.
- [low] epoch_test.lua:274 RequestTick coalescing counts scheduler._schedule calls, not tick executions.
- [low] epoch_test.lua:58 tick rollback: 2 ticks + detach vs upstream 3 ticks + Dispose (same semantics, fewer iterations).
- [low] ticker_test.lua:36 pause test skips the "ticker fires once more to process pending, then pauses" and "paused ignores requests" phases.
- [low] ticker_test.lua:116 fault-boundary test does not assert boundary fault nil (upstream asserts boundary.Fault null).
- [low] ticker width check asserts count + endpoints, not the full 300-sequence (a mid-sequence swap would pass).
- [low] trigger_test.lua:157 mass-unsubscribe disposes 901 vs upstream 900 subs (off-by-one, cosmetic; assertions identical).

No count-instead-of-order weakening exists anywhere: all ordered-log asserts use lu.assertEquals(log, {...}) (positional), matching CollectionAssert.AreEqual (verified at effect_test.lua:163-168, 325; dock_test.lua:239, 318; epoch_test.lua:461-467; memo_test.lua:112, 137).

## 5. New Lua coverage (no upstream counterpart) - brief

- reactive (~79 new): computation_test.lua white-box DependencyTracker slot tests (first-read subscribes, slot swap, stale-slot suppression, duplicate reads take 2 slots, dispose drops subs); effect_builder_test.lua full DSL surface (15 tests); signal-effect lifecycle (mirror, reset-to-nil drops subscription, selector-flip unsubscribes - stronger than upstream); memo named/static-trigger/subscribe constructors (7); phase spawn-when-gate-true + dynamic-deps-removed-while-unmounted (5); reaction dynamic-deps-after-first-fire + cleanup ordering (9); state constructor forms, custom equals, dispatch-set semantics, re-entrant set queuing (19); trigger tombstone compaction (trigger_test.lua:93 - upstream has no compaction test) and duplicate subscriptions.
- runtime (~20 new): lambda_epoch_test.lua (4 - no upstream test file exists for LambdaEpoch); epoch extras (sealed builders, detach deferral during init/tick, coordinate generation + depth/width fallback, exported-nil vs missing, extension ctor name); coords extras (constants match upstream bit budget, value-semantic extend, unsigned high-bit compare); tree extras (auto-fault recording, frame snapshot structure, 1001-epoch flush, drive-mode separation); ticker extras (on_tick sealed after bootstrap, builder sealed during child init).
- examples/base_defence (237 tests): the entire game-example integration suite (collision, power grid, turret/repair/radar, wave director, economy, e2e campaigns) - no upstream counterpart (upstream has no game tests).
- sanity_test.lua (2) and init_test.lua (3 facade-surface tests).

## 6. spec.md section 8 minimum groups - verdict

Section 8 (docs/spec.md:668-697) bullets vs reality: Epoch OK, Coordinates OK (incl. unsigned high-bit + depth/width fallback), Ticker/Tree THIN, Dock OK (churn over 255 slots at dock_test.lua:172/198), Trigger/State MISSING, Computation/Reactive OK.
- MISSING: "batched notifications" (Trigger/State group): the no-intermediate-observation property has no behavioral test; the only related Lua test (trigger_test.lua:225) checks an internal hold counter and the port semantics deliberately diverge (per-change notification documented at state_test.lua:271). If section 8 intends upstream-equivalent batching, this group is unmet; if it accepts Lua per-change semantics, the section should say so.
- THIN: "minimum pending coordinate" (Ticker/Tree): covered only in the trivial case where attach/request/coord orders coincide (ticker_test.lua:8); the invariant under arbitrary/chaotic scheduling is unverified.
- Everything else in section 8 is covered. ReadOnlyList/SpokePool/SpokeHandle-equality are not section-8 requirements but are the largest upstream-only gaps.

## 7. Notable structural gaps

- No tests/runtime/read_only_list_test.lua, spoke_pool_test.lua, or spoke_runtime_test.lua; no fault_test.lua (fault coverage is scattered across epoch_test.lua + spoke_tree_test.lua and is complete).
- spawn_eager (src/spoke/runtime/spoke_tree.lua:87) is implemented but has zero tests - the entire eager-tree feature (4 unported SpokeRuntimeTests) is unverified.
