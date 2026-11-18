# spoke

Port of the [Spoke](https://github.com/Adam4lexander/Spoke) C# reactive runtime to Lua 5.4 for the 蛋仔 (Eggy Party) UGC platform.

## Running tests

```sh
.toolcache/luarocks/bin/busted
```

The suite is [busted](https://lunarmodules.github.io/busted/) 2.2.0. Its rocks
live in the repo-local tool tree at `.toolcache/luarocks` (git-ignored), so the
suite runs without a global LuaRocks install. Provision the tree once with:

```sh
luarocks --tree .toolcache/luarocks install busted 2.2.0
```

`.busted` is the only runner configuration. It puts the repository root on the
Lua path — specs require library modules repo-root-relative
(`require("common.packages.spoke.runtime.epoch")`) — and it discovers the spec files.
Specs mirror the source tree (`tests/runtime/epoch_spec.lua`) and use
`describe` / `it`.

Coverage for the CRAP and mutation gates comes from busted's LuaCov integration
(`busted --coverage`). The gates themselves belong to dsh-uml-viewer, which
reads the committed `uml-quality.json`; see
[ADR 0008](docs/adr/0008-quality-gates-move-to-dsh-uml-viewer.md).

## require paths

Library modules resolve repo-root-relative (`require("common.packages.spoke.runtime.epoch")`
→ `./common/packages/spoke/runtime/epoch.lua`). In the 蛋仔 host, the library must be
physically placed at `common/packages/spoke/` under the consumer's script root (the host
sandbox has no `package.path`) — see `docs/eggy-host-integration-guide.md`.
