# spoke

Port of the [Spoke](https://github.com/Adam4lexander/Spoke) C# reactive runtime to Lua 5.4 for the 蛋仔 (Eggy Party) UGC platform.

## Environment

**Windows is the only supported environment** — see
[ADR 0010](docs/adr/0010-windows-native-environment.md).

- Documented commands target **PowerShell 7** and use backslashes inside command blocks.
  Quote any argument containing `@`, `$` or `;` — a bare `@me` is splatting to PowerShell.
- Never write POSIX command forms (`mkdir -p`, `ls`, `rm -rf`, `sh -c`, `chmod`) into
  documentation or scripts, and never commit a machine-absolute path: link the repository
  URL instead.
- Line endings are LF in the repository and in the working tree (`.gitattributes`); no BOM.
- Run the suite with `busted` from the global LuaRocks. A change is not finished until it
  reports `0 failures / 0 errors`; coverage is `busted --coverage`.

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues (<https://github.com/qinyuanj/spoke>), via the `gh`
CLI. The Gitea repo at <http://lzxsvn:3000/qinyuanj/spoke> is a read-only mirror — never
create, edit or close issues there, and never use `tea`. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical labels, unmodified. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context — one `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.

### Upstream reference

The upstream Spoke repository (<https://github.com/Adam4lexander/Spoke>) is the design source,
but its documentation, source and tests are not vendored here. Most porting questions are
already answered inside this repo — `docs/spec.md` §7, `docs/test-porting-audit.md`,
`CONTEXT.md` and `docs/adr/` — so read those first and go to the upstream repository only when
they do not explain the behaviour.
