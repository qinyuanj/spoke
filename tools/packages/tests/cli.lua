-- packages/tests/cli.lua — tests command

local forward = require("foundation.forward")

local M = {}

function M.usage()
  return table.concat({
    "Usage: lua tools/cli.lua tests [core|examples]",
    "",
    "LuaUnit suite under tests/. Optional filter:",
    "  (none)     all tests (core + examples)",
    "  core       tests/{runtime,reactive,acceptance,tools} plus init/sanity",
    "  examples   tests/examples/ only",
    "",
  }, "\n") .. "\n"
end

function M.main(args, env)
  return forward.with_help(M.usage, args, function(rest)
    return forward.script("tests/run.lua", rest)
  end)
end

return M
