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
Specification](https://github.com/unclebob/Acceptance-Pipeline-Specification)
through its Lua implementation
[acceptance4lua](http://lzxsvn:3000/eggy/acceptance4lua), installed as a rock
into `.toolcache/luarocks` (see `docs/toolchain.md`). `acceptance4lua`
normalizes Chinese Gherkin keywords (`功能`/`背景`/`假如`/`当`/`那么`/
`场景大纲`/`场景`/`例子`) before parsing, so feature files under `features/`
must start with `# language: zh-CN`. Each `features/*.feature` file is parsed to
JSON IR, `./acceptance-entrypoint-generator` turns that IR into a generated
entry point under `acceptance/generated/`, and the generated tests run against
the library through the acceptance4lua runtime and the project step handlers.

| Path | Role |
| --- | --- |
| `features/` | Gherkin features (`# language: zh-CN`) |
| `acceptance/steps.lua` | project step handlers (`handlers()` keyed by step text) |
| `acceptance/generated/` | generated tests (regenerated on every run, not committed) |
| `tools/acceptance_cli/` | host wrappers for the acceptance4lua commands |
| `./gherkin-parser` | one feature → JSON IR |
| `./acceptance-entrypoint-generator` | JSON IR → generated entry point |
| `./gherkin-ir-dry-checker` | advisory duplicate report over a JSON IR |
| `./gherkin-mutator` | Gherkin example-value mutation |
| `./acceptance-runner-worker` | persistent runner adapter for mutation jobs |

Handlers are keyed by the exact step text with `<placeholders>` intact and
receive the example row plus the resolved text, so one handler covers every
example of a step shape. Generated acceptance tests are kept out of the unit
suite; the step handler module is unit-tested under `tests/acceptance/`.

Acceptance mutation uses the persistent adapter with the APS JSON-lines worker
protocol:

```sh
./gherkin-mutator --feature features/reactive_core.feature \
  --steps-module acceptance.steps \
  --runner-worker ./acceptance-runner-worker \
  --level soft
```

The adapter reuses the generated entrypoint and supplies each mutation's IR via
`ACCEPTANCE_FEATURE_JSON`; protocol responses are the only data written to
standard output.

### require paths

Library modules resolve repo-root-relative (`require("src.spoke.runtime.epoch")`
→ `./src/spoke/runtime/epoch.lua`). In the 蛋仔 host, the library must be
physically placed at `src/spoke/` under the consumer's script root (the host
sandbox has no `package.path`) — see `docs/eggy-host-integration-guide.md`.

## Host integration examples

`./examples/run.sh` runs the Eggy host integration examples locally (a mock host
harness makes them work without the real host). See `examples/README.md`,
`docs/integration-best-practices.md`, and `docs/adr/0004-auto-first-integration-paradigm.md`.
