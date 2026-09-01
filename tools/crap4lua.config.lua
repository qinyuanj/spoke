-- crap4lua host configuration for spoke-lua.
--
-- CRAP = cyclomatic complexity squared x (1 - coverage)^3 + complexity, so the
-- scores are only meaningful with fresh coverage: the adapter re-runs the
-- suite under LuaCov on every collect.
--
-- Analyzed surface is the library (src/) plus the acceptance pipeline
-- (acceptance/), matching .luacov. Tests, examples and generated acceptance
-- entrypoints are excluded.
-- project_root, source_roots, adapter and report are all resolved relative to
-- this config file's directory, hence ".." for the repo root.
return {
  project_name = "spoke-lua",
  project_root = "..",
  source_roots = { "src", "acceptance" },
  coverage = {
    lanes = { "core" },
    adapter = "crap4lua_adapter.lua",
    report = "tmp/coverage/luacov.report.out",
  },
}
