# spoke

Pure Lua 5.4 port of the [Spoke](https://github.com/Adam4lexander/Spoke) C# reactive runtime.

The library has zero external dependencies and runs in standard Lua 5.4 as well as restricted embedded Lua 5.4 hosts without `io`, `os`, `package`, `debug`, or `__gc`.

Windows is the supported development environment ([ADR 0010](docs/adr/0010-windows-native-environment.md)). Commands below target PowerShell 7. Quote any argument containing `@`, `$`, or `;`.

## Usage

Place the `spoke/` directory anywhere on your Lua `package.path` (with standard `?.lua;?/init.lua` patterns) and require the facade:

```lua
local spoke = require("spoke")

local count = spoke.State.new(0)
local tree = spoke.SpokeTree.spawn(spoke.Effect.new("printer", function(s)
	print("count =", s:d(count))
end))

count:set(1)
tree:dispose()
```

Deep requires follow the module layout under `spoke/`:

```lua
local State = require("spoke.reactive.state")
local Epoch = require("spoke.runtime.epoch")
```

See [docs/spec.md](docs/spec.md) for the full API contract and [docs/integration-best-practices.md](docs/integration-best-practices.md) for host integration patterns.

## Prerequisites

Install Lua 5.4 and a global LuaRocks with `busted`:

```powershell
luarocks install busted
```

Verified with Lua 5.4.6, LuaRocks 3.12.2, and busted 2.3.0-1.

## Running checks

Run the unit test suite:

```powershell
busted
```

Run the restricted-globals sandbox lane (verifies cold loading and execution with `io`, `os`, `package`, `debug`, and `__gc` removed):

```powershell
busted --run=sandbox
```

Run static type checks with EmmyLua:

```powershell
emmylua_check .
.\tools\type-probe\run.ps1
```

Generate LuaCov coverage stats (`luacov.stats.out`, git-ignored):

```powershell
busted --coverage
```

A change is complete when `busted`, `busted --run=sandbox`, `emmylua_check .`, and `.\tools\type-probe\run.ps1` all pass with zero failures and zero warnings. `.busted` puts the repository root on `package.path` and discovers specs under `tests/`. Quality gates for CRAP and mutation belong to `dsh-uml-viewer`, which reads `uml-quality.json` ([ADR 0008](docs/adr/0008-quality-gates-move-to-dsh-uml-viewer.md)).
