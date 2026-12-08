# General-purpose Lua 5.4 library layout (`spoke/` and `spoke/init.lua`)

> **Status: accepted**
>
> Supersedes [ADR 0009](0009-package-layout-common-packages.md) (`common/packages/spoke/` and `api.lua`), [ADR 0011](0011-se-is-the-only-target-host.md) (single SE host target), [ADR 0012](0012-host-package-outside-the-core.md) (`spoke_eggy` host package), and [ADR 0013](0013-consumer-selected-distribution.md) (SE-specific distribution mirror rules).

The repository previously targeted the Eggy Party SE world editor host. That single-host constraint drove four host-specific decisions: nesting the package under `common/packages/spoke/`, exposing `api.lua` instead of `init.lua`, shipping a separate `spoke_eggy` host package, and falling back to SE's global `traceback` function.

`spoke_eggy` has been removed, and the core runtime has no dependency on any game engine or host API. Keeping SE paths and shims forces every general Lua 5.4 consumer to adopt Eggy-specific directory conventions.

## Decision

1. **Move the library to `spoke/` with `spoke/init.lua`.** Callers load the facade with `require("spoke")` and deep modules with `require("spoke.runtime.*")` or `require("spoke.reactive.*")`. Standard Lua 5.4 `package.path` (`./?.lua;./?/init.lua`) resolves the package with no path prefix workaround.
2. **Remove Eggy SE host code, probes, and shims.** Delete `common/packages/spoke_eggy/`, `tests/host/spoke_eggy_spec.lua`, `meta/se_host.lua`, `tools/se-sandbox-probe/`, `tools/se-teardown-probe/`, `docs/eggy-host-integration-guide.md`, and the SE-specific research notes. Drop the global `traceback` fallback in `spoke/runtime/spoke_error.lua` and `spoke/runtime/spoke_exception.lua` while keeping the guarded `debug.traceback` check so embedded hosts without `debug` still degrade cleanly.
3. **Keep a general restricted-globals sandbox lane.** Retain `busted --run=sandbox` and `tests/source_sandbox_spec.lua` scoped to `spoke/` without `io`, `os`, `package`, `debug`, or `__gc`. Drop SE-only bans on standard Lua 5.4 functions (`rawset`, `rawequal`, `table.pack`).
4. **Preserve historical ADR bodies.** Add supersession pointers to ADR 0009, 0011, 0012, and 0013 without rewriting their original rationale.

## Considered options

- **Keep `common/packages/spoke/` and `api.lua` after deleting `spoke_eggy`.** Rejected because `common/packages/` and `api.lua` exist only for SE's directory layout and `require` rules, creating needless friction for every other Lua 5.4 consumer.
- **Keep a compatibility shim at `common/packages/spoke/api.lua`.** Rejected because maintaining two module roots duplicates load paths and invites `package.loaded` identity splits across `require("spoke")` and `require("common.packages.spoke.api")`.
- **Delete the `sandbox` test lane entirely.** Rejected because proving zero dependency on `io`, `os`, `package`, `debug`, and `__gc` remains useful for any embedded Lua 5.4 host.

## Consequences

- Consumers drop `spoke/` onto any standard Lua 5.4 `package.path` and call `require("spoke")`.
- `tests/package_boundary_spec.lua` guards that `spoke/` requires only `spoke.*` and exposes `spoke/init.lua`.
- Live documentation (`README.md`, `AGENTS.md`, `GLOSSARY.md`, `docs/spec.md`, `docs/integration-best-practices.md`) describes a general-purpose Lua 5.4 library.
