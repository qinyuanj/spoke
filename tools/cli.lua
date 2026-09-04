-- tools/cli.lua — the toolchain's public face.
--
-- Usage:
--   lua tools/cli.lua <command> [args...]
--   lua tools/cli.lua --help | -h
--
-- Dispatch: a closed command table in this file. Look up the name, require
-- packages.<pkg>.cli, call cli.main(args, env), then os.exit.
--
-- Exit codes: 0 success / 1 business failure / 2 usage error (unknown
-- command, failed require). Packages handle --help/-h and return 0.
--
-- Each package returns { main = function(args, env) -> code, usage = function() -> string }.
local REQUIRED_AS = ...

local commands = {
  { name = "tests",      pkg = "tests",      summary = "LuaUnit suite under tests/ (core|examples)" },
  { name = "acceptance", pkg = "acceptance", summary = "features/*.feature -> gherkin-parser -> generated tests -> run" },
  { name = "property",   pkg = "property",   summary = "randomized invariants under tests/property/" },
  { name = "coverage",   pkg = "coverage",   summary = "LuaCov over src/ and acceptance/" },
  { name = "crap",       pkg = "crap",       summary = "CRAP risk scores (crap4lua); re-runs coverage first" },
  { name = "arch-view",  pkg = "arch_view",  summary = "arch_view dependency gate; scan/viewer are diagnostics" },
}

local function module_dir()
  local source = debug.getinfo(1, "S").source or "@tools/cli.lua"
  local normalized = tostring(source):gsub("\\", "/"):gsub("^@", "")
  return normalized:match("^(.*)/[^/]+$") or "tools"
end

-- Script locates repo_root: source "@tools/cli.lua" (run from the repo root)
-- returns ".".
local function repo_root()
  local dir = module_dir()
  return dir:match("^(.*)/[^/]+$") or "."
end

local function usage()
  local lines = {
    "Usage: lua tools/cli.lua <command> [args...]",
    "",
    "Commands:",
  }
  for _, entry in ipairs(commands) do
    lines[#lines + 1] = string.format("  %-12s %s", entry.name, entry.summary)
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "lua tools/cli.lua <command> --help   command help (package usage)"
  return table.concat(lines, "\n") .. "\n"
end

local root = repo_root()
package.path = package.path .. ";" .. root .. "/tools/?.lua;" .. root .. "/?.lua;" .. root .. "/?/init.lua"

local M = {
  commands = commands,
  usage = usage,
}

function M.run(raw_args, env)
  raw_args = raw_args or {}
  local name = raw_args[1]
  if name == nil or name == "--help" or name == "-h" then
    io.write(usage())
    return 0
  end

  local entry
  for _, candidate in ipairs(commands) do
    if candidate.name == name then
      entry = candidate
      break
    end
  end
  if entry == nil then
    io.stderr:write("unknown command: " .. name .. "\n\n" .. usage())
    return 2
  end

  local ok, cli = pcall(require, "packages." .. entry.pkg .. ".cli")
  if not ok or type(cli) ~= "table" or type(cli.main) ~= "function" then
    io.stderr:write("failed to load command: " .. name .. " (packages." .. entry.pkg .. ".cli)\n")
    io.stderr:write(tostring(cli) .. "\n\n")
    io.stderr:write(usage())
    return 2
  end

  local rest = {}
  for i = 2, #raw_args do
    rest[#rest + 1] = raw_args[i]
  end

  local call_env = env or {
    repo_root = root,
    command = "lua tools/cli.lua " .. name,
  }
  local code = cli.main(rest, call_env)
  return type(code) == "number" and code or 0
end

if REQUIRED_AS == "cli" or REQUIRED_AS == "tools.cli" then
  return M
end

if _VERSION ~= "Lua 5.4" then
  local lua54 = require("foundation.lua54")
  local shell = require("foundation.shell")
  local bin, err = lua54.require_bin()
  if not bin then
    io.stderr:write(err .. "\n")
    os.exit(1)
  end
  local cmd = { bin, arg[0] or "tools/cli.lua" }
  for i = 1, #(arg or {}) do
    cmd[#cmd + 1] = arg[i]
  end
  os.exit(shell.exec(cmd))
end

os.exit(M.run(arg or {}))
