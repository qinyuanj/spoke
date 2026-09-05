-- Unit tests for the toolchain CLI: closed command table, dispatch, package
-- shape, Lua 5.4 detection, and shell quoting.
package.path = "./tools/?.lua;" .. package.path

local lu = require("luaunit")
local cli = require("cli")
local lua54 = require("foundation.lua54")
local shell = require("foundation.shell")

-- The suite can run as `lua tests/run.lua` (arg[-1] is the interpreter) or as
-- `lua -lluacov tests/run.lua` under coverage (arg[-1] is the -l flag); use the
-- shared arg walk from foundation.lua54 so spawned subprocesses reuse the same
-- Lua binary in both modes.
local function suite_lua()
  return lua54.interpreter() or "lua"
end

local function with_captured_io(fn)
  local out, err = {}, {}
  local old_write = io.write
  local old_stderr = io.stderr
  io.write = function(...)
    out[#out + 1] = table.concat({ ... })
  end
  io.stderr = {
    write = function(_, ...)
      err[#err + 1] = table.concat({ ... })
    end,
  }
  local ok, result = pcall(fn)
  io.write = old_write
  io.stderr = old_stderr
  if not ok then
    error(result)
  end
  return result, table.concat(out), table.concat(err)
end

TestToolsCli = {}

function TestToolsCli.test_usage_lists_every_closed_command()
  local text = cli.usage()
  lu.assertStrContains(text, "lua tools/cli.lua <command>")
  lu.assertStrContains(text, "LuaUnit suite under tests/ (core)")
  for _, entry in ipairs(cli.commands) do
    lu.assertStrContains(text, entry.name)
  end
end

function TestToolsCli.test_help_exits_zero()
  local code, out = with_captured_io(function()
    return cli.run({ "--help" })
  end)
  lu.assertEquals(code, 0)
  lu.assertStrContains(out, "tests")
  lu.assertStrContains(out, "arch-view")
end

function TestToolsCli.test_missing_command_prints_usage()
  local code, out = with_captured_io(function()
    return cli.run({})
  end)
  lu.assertEquals(code, 0)
  lu.assertStrContains(out, "Commands:")
end

function TestToolsCli.test_unknown_command_is_a_usage_error()
  local code, _, err = with_captured_io(function()
    return cli.run({ "not-a-command" })
  end)
  lu.assertEquals(code, 2)
  lu.assertStrContains(err, "unknown command: not-a-command")
end

function TestToolsCli.test_every_package_exports_main_and_usage()
  for _, entry in ipairs(cli.commands) do
    local ok, pkg = pcall(require, "packages." .. entry.pkg .. ".cli")
    lu.assertTrue(ok, tostring(pkg))
    lu.assertEquals(type(pkg), "table", entry.name)
    lu.assertEquals(type(pkg.main), "function", entry.name .. ".main")
    lu.assertEquals(type(pkg.usage), "function", entry.name .. ".usage")
    lu.assertStrContains(pkg.usage(), "lua tools/cli.lua " .. entry.name)
  end
end

function TestToolsCli.test_command_help_exits_zero_without_running_the_lane()
  for _, entry in ipairs(cli.commands) do
    local code, out = with_captured_io(function()
      return cli.run({ entry.name, "--help" })
    end)
    lu.assertEquals(code, 0, entry.name)
    lu.assertStrContains(out, "lua tools/cli.lua " .. entry.name)
  end
end

function TestToolsCli.test_script_help_exits_zero()
  local lua = suite_lua()
  local pipe = io.popen(shell.quote(lua) .. " tools/cli.lua --help")
  local out = pipe:read("a")
  local ok, kind, code = pipe:close()
  lu.assertEquals(shell.exit_code(ok, kind, code), 0)
  lu.assertStrContains(out, "tests")
  lu.assertStrContains(out, "arch-view")
end

function TestToolsCli.test_script_unknown_command_exits_two()
  local lua = suite_lua()
  local pipe = io.popen(shell.quote(lua) .. " tools/cli.lua not-a-command 2>&1")
  local out = pipe:read("a")
  local ok, kind, code = pipe:close()
  lu.assertEquals(shell.exit_code(ok, kind, code), 2)
  lu.assertStrContains(out, "unknown command: not-a-command")
end

function TestToolsCli.test_tests_and_coverage_usage_no_longer_advertise_examples()
  -- The repository is distributed as a library: examples/ and tests/examples/
  -- are not part of the shipped tree, so the lanes must not advertise them.
  for _, pkg in ipairs({ "packages.tests.cli", "packages.coverage.cli" }) do
    local ok, cli = pcall(require, pkg)
    lu.assertTrue(ok, tostring(cli))
    lu.assertStrContains(cli.usage(), pkg == "packages.tests.cli"
      and "Usage: lua tools/cli.lua tests [core]"
      or "Usage: lua tools/cli.lua coverage [core]")
    lu.assertNotStrContains(cli.usage(), "examples", false, pkg)
  end
end

TestToolsLua54 = {}

function TestToolsLua54.test_interpreter_skips_option_tokens()
  lu.assertEquals(lua54.interpreter({ [-2] = "lua", [-1] = "-lluacov", [0] = "tests/run.lua" }), "lua")
  lu.assertEquals(lua54.interpreter({ [-2] = "lua5.4", [-1] = "-E", [0] = "tests/run.lua" }), "lua5.4")
  lu.assertEquals(lua54.interpreter({ [-1] = "/opt/homebrew/opt/lua@5.4/bin/lua", [0] = "tests/run.lua" }),
    "/opt/homebrew/opt/lua@5.4/bin/lua")
  lu.assertNil(lua54.interpreter({}))
end

function TestToolsLua54.test_detect_prefers_lua54_bin()
  local bin = lua54.detect({
    getenv = function(name)
      if name == "LUA54_BIN" then
        return "/opt/custom/lua5.4"
      end
    end,
    command_exists = function()
      return false
    end,
    is_executable = function()
      return false
    end,
    is_lua54 = function()
      return false
    end,
  })
  lu.assertEquals(bin, "/opt/custom/lua5.4")
end

function TestToolsLua54.test_detect_walks_path_candidates()
  local seen = {}
  local bin = lua54.detect({
    getenv = function()
      return nil
    end,
    command_exists = function(name)
      seen[#seen + 1] = name
      return name == "lua"
    end,
    is_executable = function()
      return false
    end,
    is_lua54 = function(name)
      return name == "lua"
    end,
  })
  lu.assertEquals(bin, "lua")
  lu.assertEquals(seen[1], "lua5.4")
end

function TestToolsLua54.test_detect_returns_nil_when_nothing_matches()
  local bin = lua54.detect({
    getenv = function()
      return nil
    end,
    command_exists = function()
      return false
    end,
    is_executable = function()
      return false
    end,
    is_lua54 = function()
      return false
    end,
  })
  lu.assertNil(bin)
end

TestToolsShell = {}

function TestToolsShell.test_quote_wraps_and_escapes_apostrophes()
  lu.assertEquals(shell.quote("plain"), "'plain'")
  lu.assertEquals(shell.quote("it's"), "'it'\\''s'")
end

function TestToolsShell.test_exit_code_normalizes_lua54_and_numeric_status()
  lu.assertEquals(shell.exit_code(true, "exit", 0), 0)
  lu.assertEquals(shell.exit_code(nil, "exit", 2), 2)
  lu.assertEquals(shell.exit_code(0), 0)
  lu.assertEquals(shell.exit_code(1), 1)
  lu.assertEquals(shell.exit_code(nil, "signal", 15), 1)
end

function TestToolsShell.test_build_command_quotes_each_token()
  lu.assertEquals(shell.build_command({ "lua", "tools/cli.lua", "tests" }),
    "'lua' 'tools/cli.lua' 'tests'")
end
