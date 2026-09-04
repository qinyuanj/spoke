# Toolchain

The quality lanes for spoke-lua. Each one is an explicit command; there are no
wrapper tasks that stand in for the real tools.

| Lane | Command | What it does |
|---|---|---|
| Unit tests | `lua tools/cli.lua tests [core\|examples]` | LuaUnit suite under `tests/` |
| Acceptance | `lua tools/cli.lua acceptance [feature]` | `features/*.feature` → acceptance4lua parser → generated tests → run |
| Acceptance mutation | `./gherkin-mutator --feature <feature> --steps-module acceptance.steps --runner-worker ./acceptance-runner-worker --level soft` | APS example-value mutation against generated tests |
| Property tests | `lua tools/cli.lua property` | randomized invariants under `tests/property/`, kept out of the normal suite |
| Coverage | `lua tools/cli.lua coverage [core\|examples]` | LuaCov over `src/` and `acceptance/` |
| CRAP | `lua tools/cli.lua crap report \| summary` | crap4lua risk scores; re-runs coverage first |
| Duplication | dry4lua over `src acceptance` and `examples` | structural duplicate detection |
| Mutation sites | mutate4lua `--scan` per file | counts mutation sites without running mutation tests |
| Architecture | `lua tools/cli.lua arch-view check` | arch_view dependency gate; `scan`/`viewer` are diagnostics |

Run one constitution tool at a time. Worker-limited tools take at most 4
workers. Mutation runs are differential against the source manifest.

## Installing the Lua tools

The analysis tools are Lua rocks installed into a per-worktree tree at
`.toolcache/luarocks` (git-ignored). `lua tools/cli.lua` puts that tree on
`LUA_PATH` for coverage/crap/arch-view; override the location with
`SPOKE_LUA_TOOLS`.

Sources: `acceptance4lua`, `mutate4lua`, `crap4lua`, `dry4lua` and `arch-view`
from `http://lzxsvn:3000/eggy/<name>`, each built at its current upstream HEAD:

```sh
git clone http://lzxsvn:3000/eggy/<name> .toolcache/src/<name>
cd .toolcache/src/<name>
luarocks --lua-dir /opt/homebrew/opt/lua@5.4 --lua-version 5.4 \
  --tree .toolcache/luarocks make <name>-<version>.rockspec
```

Run `luarocks make` from the rockspec's own directory: the builtin encoder
copies modules relative to the current working directory, so invoking it from
the repo root fails on the first nested module. `acceptance4lua` is the
acceptance pipeline runtime; `lua tools/cli.lua acceptance` requires it and
reports when it is missing.

`crap4lua` and `arch_view` ship Lua modules only, so the repo carries the thin
host entrypoints they require: `tools/crap.lua` with `tools/crap4lua.config.lua`,
`tools/crap4lua_adapter.lua` and `tools/crap4lua.tiers.lua`, and `tools/arch.lua`
with `tools/arch_view.config.json`. The public face is `lua tools/cli.lua`.

The acceptance mutation lane uses `acceptance-runner-worker` as its persistent
JSON-lines runner adapter. It reuses the generated
`feature_acceptance_spec.lua` entrypoint and passes each mutation's IR through
`ACCEPTANCE_FEATURE_JSON`, so generated test logic remains unchanged across
mutations.

## Coverage and CRAP

CRAP is `complexity² × (1 − coverage)³ + complexity`, so a score is only
meaningful with fresh coverage; `lua tools/cli.lua crap report` re-runs the suite
under LuaCov before scoring. The measured surface is `src/` plus `acceptance/` —
the library and the project step handlers. `examples/` is demo code
verified by `lua tools/cli.lua tests examples`; it is excluded because
instrumenting its long-running simulation tests costs minutes per run for no
signal about the library.

Coverage goals per tier live in `tools/crap4lua.tiers.lua` and are enforced by
`lua tools/cli.lua crap summary --tier-config tools/crap4lua.tiers.lua --gate`.
The gate's max-CRAP threshold is 10, matching the constitution's CRAP rule;
`--gate-threshold` overrides it.

Known-good residuals: a few fully covered complexity-6 functions sit above the
tool's 5.0 default but at or below the constitution's 10. Each answers one
question (e.g. the ported `Heap._heapify_down`, `SpokeError.log`'s error-class
chain), so they are not split into helpers that take booleans the caller
already knew.

## Known-good residuals

Findings that were assessed and deliberately left as they are:

- **dry4lua: `EffectBuilder.memo` vs `EffectBuilder.reaction`.** Both are
  three-line adapters over the shared `call_block_factory`; the only difference
  is which class they mount. Collapsing them into a generated method would hide
  where `memo` and `reaction` are defined.
- **dry4lua: the three effect-mounting step handlers in `acceptance/steps.lua`.**
  Each registers a different Gherkin step; the shared shape is the registration
  itself. Merging them would hide what each step means.
- **dry4lua: the count-assert step pair in `acceptance/steps.lua`**
  (`effect_ran_times` vs `memo_computed_times`). Both parse a number from their
  step text and compare it; the step text, field and labels are the only
  differences, and each stays next to the step it implements.
- **dry4lua: `ticker.make_tick_block` vs `tree_queue.make_comparator`.** Both
  are closure factories, which is all they have in common — an artifact of
  structural matching, not shared behavior.
- **arch_view: six waived dependency cycles** (`tools/arch_view.config.json`).
  Each is a mutually recursive pair the port inherits from upstream, where both
  halves live in one C# assembly: the reactive primitives and their builders,
  Dock reaching the reactive layer, and `EpochBuilder:log` mounting a
  LambdaEpoch. Each waiver carries its reason; the gate fails on any new cycle.
