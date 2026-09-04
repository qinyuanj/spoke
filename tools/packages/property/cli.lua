-- packages/property/cli.lua — property command

local forward = require("foundation.forward")

local M = {}

function M.usage()
  return table.concat({
    "Usage: lua tools/cli.lua property",
    "",
    "Randomized invariants under tests/property/, kept out of the normal suite.",
    "Replay a seed with SPOKE_PROPERTY_SEED; case count with SPOKE_PROPERTY_CASES.",
    "",
  }, "\n") .. "\n"
end

function M.main(args, env)
  return forward.with_help(M.usage, args, function(rest)
    return forward.script("tests/property/run.lua", rest)
  end)
end

return M
