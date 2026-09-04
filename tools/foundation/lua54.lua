-- Locate a Lua 5.4 interpreter. PATH candidates first (verified by version),
-- then brew's keg-only lua@5.4. LUA54_BIN overrides.

local shell = require("foundation.shell")

local M = {}

local CANDIDATES = {
  "lua5.4",
  "lua-5.4",
  "lua",
}

local KEGS = {
  "/opt/homebrew/opt/lua@5.4/bin/lua5.4",
  "/usr/local/opt/lua@5.4/bin/lua5.4",
}

local function env_value(name, getenv)
  local value = getenv(name)
  if value == nil or value == "" then
    return nil
  end
  return value
end

local function default_is_executable(path)
  local ok, kind, code = os.execute("test -x " .. shell.quote(path))
  return shell.exit_code(ok, kind, code) == 0
end

local function default_is_lua54(candidate)
  local ok, kind, code = os.execute(
    shell.quote(candidate) .. " -e 'assert(_VERSION == \"Lua 5.4\")' >/dev/null 2>&1"
  )
  return shell.exit_code(ok, kind, code) == 0
end

function M.detect(opts)
  opts = opts or {}
  local getenv = opts.getenv or os.getenv
  local command_exists = opts.command_exists or shell.command_exists
  local is_executable = opts.is_executable or default_is_executable
  local is_lua54 = opts.is_lua54 or default_is_lua54

  local override = env_value("LUA54_BIN", getenv)
  if override ~= nil then
    return override
  end

  for _, candidate in ipairs(CANDIDATES) do
    if command_exists(candidate) and is_lua54(candidate) then
      return candidate
    end
  end

  for _, keg in ipairs(KEGS) do
    if is_executable(keg) and is_lua54(keg) then
      return keg
    end
  end

  return nil
end

function M.require_bin(opts)
  local bin = M.detect(opts)
  if bin then
    return bin
  end
  return nil, "error: no Lua 5.4 interpreter found (brew install lua@5.4)"
end

-- The interpreter that started this process, walking arg backward past
-- option tokens: under `lua -lluacov script.lua` arg[-1] is the -l flag, not
-- the interpreter. Returns nil when it cannot be determined. Accepts an arg
-- table for testing; defaults to the global arg.
local function arg_interpreter(args)
  args = args or arg
  if type(args) ~= "table" then
    return nil
  end
  for i = -1, -16, -1 do
    local token = args[i]
    if token == nil then
      break
    end
    if token:sub(1, 1) ~= "-" then
      return token
    end
  end
  return nil
end

function M.interpreter(args)
  return arg_interpreter(args)
end

-- Prefer the current interpreter when it already is 5.4, so subprocesses
-- match the process that dispatched them. Skip option tokens: under
-- `lua -lluacov script.lua` arg[-1] is a flag, not the interpreter.
function M.current_or_detect(opts)
  if _VERSION == "Lua 5.4" then
    local bin = arg_interpreter()
    if bin then
      return bin
    end
  end
  return M.require_bin(opts)
end

return M
