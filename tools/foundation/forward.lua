-- Shared package-cli helpers: --help routing and forwarding to a Lua script.

local lua54 = require("foundation.lua54")
local shell = require("foundation.shell")
local tool_path = require("foundation.tool_path")

local M = {}

function M.with_help(usage, args, body)
  for _, value in ipairs(args or {}) do
    if value == "--help" or value == "-h" then
      io.write(usage())
      return 0
    end
  end
  return body(args or {})
end

function M.script(script, args, opts)
  opts = opts or {}
  local bin, err = lua54.current_or_detect()
  if not bin then
    io.stderr:write(err .. "\n")
    return 1
  end

  local env
  if opts.tools then
    env, err = tool_path.env_assigns()
    if not env then
      io.stderr:write(err .. "\n")
      return 1
    end
  end

  local cmd = { bin }
  for _, flag in ipairs(opts.lua_flags or {}) do
    cmd[#cmd + 1] = flag
  end
  cmd[#cmd + 1] = script
  for _, value in ipairs(args or {}) do
    cmd[#cmd + 1] = value
  end
  return shell.exec(cmd, env)
end

return M
