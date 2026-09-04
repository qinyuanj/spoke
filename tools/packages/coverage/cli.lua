-- packages/coverage/cli.lua — coverage command

local forward = require("foundation.forward")
local lua54 = require("foundation.lua54")
local shell = require("foundation.shell")
local tool_path = require("foundation.tool_path")

local M = {}

function M.usage()
  return table.concat({
    "Usage: lua tools/cli.lua coverage [core|examples]",
    "",
    "Run the suite under LuaCov and write tmp/coverage/luacov.report.out.",
    "crap4lua consumes that report, so this runs before `lua tools/cli.lua crap`.",
    "",
  }, "\n") .. "\n"
end

local function run_coverage(args)
  local env, err = tool_path.env_assigns()
  if not env then
    io.stderr:write(err .. "\n")
    return 1
  end
  local bin
  bin, err = lua54.current_or_detect()
  if not bin then
    io.stderr:write(err .. "\n")
    return 1
  end

  shell.exec({ "mkdir", "-p", "tmp/coverage" })
  shell.exec({ "rm", "-f", "tmp/coverage/luacov.stats.out", "tmp/coverage/luacov.report.out" })

  local code = forward.script("tests/run.lua", args, {
    tools = true,
    lua_flags = { "-lluacov" },
  })
  if code ~= 0 then
    return code
  end

  code = shell.exec({
    bin,
    "-e",
    'local r = require("luacov.runner"); r.run_report(r.load_config(".luacov"))',
  }, env)
  if code ~= 0 then
    return code
  end

  io.write("coverage report: tmp/coverage/luacov.report.out\n")
  return 0
end

function M.main(args, env)
  return forward.with_help(M.usage, args, run_coverage)
end

return M
