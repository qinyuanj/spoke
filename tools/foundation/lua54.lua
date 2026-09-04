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

-- Prefer the current interpreter when it already is 5.4, so subprocesses
-- match the process that dispatched them.
function M.current_or_detect(opts)
  if _VERSION == "Lua 5.4" and arg and arg[-1] then
    return arg[-1]
  end
  return M.require_bin(opts)
end

return M
