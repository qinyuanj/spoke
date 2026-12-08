# spoke

Pure Lua 5.4 port of the [Spoke](https://github.com/Adam4lexander/Spoke) C# reactive runtime.

## Environment

**Windows is the only supported development environment.** See [ADR 0010](docs/adr/0010-windows-native-environment.md).

- Write documented commands for **PowerShell 7** and use backslashes inside command blocks. Quote any argument containing `@`, `$`, or `;`, because a bare `@me` triggers splatting in PowerShell.
- Do not write POSIX command forms (`mkdir -p`, `ls`, `rm -rf`, `sh -c`, `chmod`) in documentation or scripts. Do not commit machine-absolute paths; link the repository URL instead.
- Keep LF line endings in the repository and working tree (`.gitattributes`), with no BOM.
- Run the suite with `busted` from the global LuaRocks installation. Coverage uses `busted --coverage`.
- Two test lanes exist: `busted` (the full suite) and `busted --run=sandbox`, which cold-loads `spoke` with `io`, `os`, `package`, and `debug` removed, `__gc` forbidden (weak tables via `__mode` remain permitted), and `require` confined to `spoke.*`.
- Static type checks run with `emmylua_check .` and `.\tools\type-probe\run.ps1`.
- A change is not finished until `busted`, `busted --run=sandbox`, `emmylua_check .`, and `.\tools\type-probe\run.ps1` all report zero failures, zero errors, and zero warnings.

## Package layout

- `spoke/init.lua` is the public facade (`require("spoke")`).
- `spoke/runtime/` holds the execution tree and scheduler.
- `spoke/reactive/` holds triggers, state, computations, and reactive variants.
- `spoke/` must stay zero-dependency and require only `spoke.*` modules (`tests/package_boundary_spec.lua`).

## Agent skills

### Issue tracker

Issues live in GitHub Issues (<https://github.com/qinyuanj/spoke>) via the `gh` CLI. The Gitea repo at <http://lzxsvn:3000/qinyuanj/spoke> is a read-only mirror. Do not create, edit, or close issues there, and do not use `tea`. See `docs/agents/issue-tracker.md`.

### Triage labels

Use the five canonical labels unmodified. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout: `GLOSSARY.md` and `docs/adr/` at the repo root. See `docs/agents/domain.md`.

### Design reference

Read `docs/spec.md`, `GLOSSARY.md`, `docs/integration-best-practices.md`, and `docs/adr/`. These local materials cover ordinary development and review.
