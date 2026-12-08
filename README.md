# spoke

Port of the [Spoke](https://github.com/Adam4lexander/Spoke) C# reactive runtime to Lua 5.4 for the 蛋仔 (Eggy Party) UGC platform, targeting its **SE (world editor)** host.

Windows is the only supported environment
([ADR 0010](docs/adr/0010-windows-native-environment.md)). Commands are written for
PowerShell 7; quote any argument containing `@`, `$` or `;`.

## Prerequisites

Lua 5.4 and a global LuaRocks with busted installed:

```powershell
luarocks install busted
```

Verified with Lua 5.4.6, LuaRocks 3.12.2 and busted 2.3.0-1; older busted is untested.

## Running tests

```powershell
busted
```

A change is finished only when this reports `0 failures / 0 errors` (299 successes when
this was written). `.busted` is the only runner configuration: it puts the
repository root on the Lua path — specs require library modules repo-root-relative
(`require("common.packages.spoke.runtime.epoch")`) — and it discovers the spec files.
Specs mirror the source tree (`tests/runtime/epoch_spec.lua`) and use `describe` / `it`.

Coverage for the CRAP and mutation gates comes from busted's LuaCov integration:

```powershell
busted --coverage
```

It writes `luacov.stats.out` (git-ignored). The gates themselves belong to
dsh-uml-viewer, which reads the committed `uml-quality.json`; see
[ADR 0008](docs/adr/0008-quality-gates-move-to-dsh-uml-viewer.md).

PowerShell 7 speaks UTF-8, so spec names and messages with Chinese characters print
as-is; a legacy console needs `chcp 65001` first.

## require paths

Library modules resolve repo-root-relative (`require("common.packages.spoke.runtime.epoch")`
→ `./common/packages/spoke/runtime/epoch.lua`). In the 蛋仔 SE host, the library must be
physically placed at `common/packages/spoke/` under the consumer's script project root (the
host sandbox has no `package.path`, and `require` cannot cross ends — `common/` is the
both-ends directory) — see `docs/eggy-host-integration-guide.md`.
