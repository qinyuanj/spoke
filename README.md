# spoke-lua

Port of the [Spoke](https://github.com/Adam4lexander/Spoke) C# reactive runtime to Lua 5.4 for the 蛋仔 (Eggy Party) UGC platform.

## Running tests

```sh
lua tools/cli.lua tests
```

Requires a Lua 5.4 interpreter (`brew install lua@5.4`; the CLI finds it on
PATH or in brew's keg). [LuaUnit](https://github.com/bluebird75/luaunit) is
vendored at `tests/vendor/luaunit.lua` — no other environment dependencies.

The acceptance, property, coverage, CRAP, duplication and architecture lanes
are listed in `docs/toolchain.md`.

Test files mirror the source tree (`tests/runtime/epoch_test.lua`) and are
discovered automatically by `tests/run.lua` (`tests/**/*_test.lua`).

## Acceptance tests

```sh
lua tools/cli.lua acceptance                 # every feature under features/
lua tools/cli.lua acceptance reactive_core   # one feature, by file stem
```

The pipeline follows the [Acceptance Pipeline
Specification](https://github.com/unclebob/Acceptance-Pipeline-Specification):
each `features/*.feature` file is parsed to JSON IR by the APS-supplied
`gherkin-parser`, `./acceptance-entrypoint-generator` turns that IR into a
generated entry point under `acceptance/generated/`, and the generated tests run
against the library through the acceptance runtime and the project step
handlers.

| Path | Role |
| --- | --- |
| `features/` | Gherkin features |
| `acceptance/generator.lua` | IR → generated entry point plus metadata |
| `acceptance/runtime.lua` | scenario expansion and step dispatch |
| `acceptance/steps.lua` | project step handlers |
| `acceptance/generated/` | generated tests (regenerated on every run, not committed) |

Step patterns capture placeholder *names* (`the state is set to <new_value>`)
and read the value for that name from the current example row, so one handler
covers every example of a step shape. Generated acceptance tests are kept out of
the unit suite; the acceptance modules themselves are unit-tested under
`tests/acceptance/`.

### require paths

Library modules resolve repo-root-relative (`require("src.spoke.runtime.epoch")`
→ `./src/spoke/runtime/epoch.lua`). In the 蛋仔 host, the library must be
physically placed at `src/spoke/` under the consumer's script root (the host
sandbox has no `package.path`) — see `docs/eggy-host-integration-guide.md`.

## Host integration examples

`./examples/run.sh` runs the Eggy host integration examples locally (a mock host
harness makes them work without the real host). See `examples/README.md`,
`docs/integration-best-practices.md`, and `docs/adr/0004-auto-first-integration-paradigm.md`.
