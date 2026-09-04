-- packages/arch_view/cli.lua — arch-view command

local forward = require("foundation.forward")

local M = {}

function M.usage()
  return table.concat({
    "Usage: lua tools/cli.lua arch-view [check] [args...]",
    "",
    "arch_view dependency-boundary analysis:",
    "  lua tools/cli.lua arch-view check                              gate",
    "  lua tools/cli.lua arch-view scan --out tmp/architecture.json   diagnostic",
    "  lua tools/cli.lua arch-view viewer --out-dir tmp/arch-viewer   diagnostic",
    "",
    "check is the gate; scan and viewer write under tmp/. Remaining args pass",
    "through to tools/arch.lua.",
    "",
  }, "\n") .. "\n"
end

function M.main(args, env)
  return forward.with_help(M.usage, args, function(rest)
    return forward.script("tools/arch.lua", rest, { tools = true })
  end)
end

return M
