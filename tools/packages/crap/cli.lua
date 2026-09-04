-- packages/crap/cli.lua — crap command

local forward = require("foundation.forward")

local M = {}

function M.usage()
  return table.concat({
    "Usage: lua tools/cli.lua crap [args...]",
    "",
    "CRAP risk hotspots (crap4lua). Typical:",
    "  lua tools/cli.lua crap report --out tmp/crap_report.json",
    "  lua tools/cli.lua crap summary --in-json tmp/crap_report.json --gate",
    "",
    "report re-runs the suite under LuaCov first: CRAP scores without fresh",
    "coverage are invalid. Remaining args pass through to tools/crap.lua.",
    "",
  }, "\n") .. "\n"
end

function M.main(args, env)
  return forward.with_help(M.usage, args, function(rest)
    return forward.script("tools/crap.lua", rest, { tools = true })
  end)
end

return M
