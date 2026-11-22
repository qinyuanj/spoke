# spoke

Port of the [Spoke](https://github.com/Adam4lexander/Spoke) C# reactive runtime to Lua 5.4 for the 蛋仔 (Eggy Party) UGC platform, targeting its **SE (world editor)** host.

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
- Two lanes: `busted` (the suite) and `busted --run=sandbox`, which loads the library with
  the SE global set installed — no `io`/`os`/`package`/`debug`, no `__gc` (measured `__mode` weak tables are permitted), and
  `require` confined to the package. Neither lane sees the other's files, and a change is
  not finished until both report `0 failures / 0 errors`.

## Agent skills

### Issue tracker

Issues live in this repo's GitHub Issues (<https://github.com/qinyuanj/spoke>), via the `gh`
CLI. The Gitea repo at <http://lzxsvn:3000/qinyuanj/spoke> is a read-only mirror — never
create, edit or close issues there, and never use `tea`. See `docs/agents/issue-tracker.md`.

### Triage labels

The five canonical labels, unmodified. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context — one `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.

### Design reference

The design guidance needed for implementation and review is kept in this repository. Read
`docs/spec.md`, `CONTEXT.md`, `docs/adr/` and the relevant `.agents/skills/spoke/references/`
documents. These local materials are sufficient for ordinary development and review.
