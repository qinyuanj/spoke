-- Command-line helpers: quoting, argv assembly, and os.execute status.
-- Does not start processes of its own beyond os.execute of a finished command.

local shell = {}

function shell.quote(value)
  local text = tostring(value or "")
  return "'" .. text:gsub("'", "'\\''") .. "'"
end

function shell.build_command(args)
  local parts = {}
  for _, value in ipairs(args or {}) do
    parts[#parts + 1] = shell.quote(value)
  end
  return table.concat(parts, " ")
end

-- Lua 5.4 returns (ok, kind, code); some hosts return a numeric status.
-- Collapse both to a single process exit code.
function shell.exit_code(ok, kind, code)
  if type(ok) == "number" then
    return ok
  end
  if kind == "exit" then
    return code or (ok and 0 or 1)
  end
  if kind == "signal" then
    return 1
  end
  return ok and 0 or 1
end

function shell.exec(args, env)
  local assigns = {}
  if type(env) == "table" then
    local keys = {}
    for key in pairs(env) do
      keys[#keys + 1] = key
    end
    table.sort(keys)
    for _, key in ipairs(keys) do
      assigns[#assigns + 1] = key .. "=" .. shell.quote(env[key])
    end
  end
  local command = shell.build_command(args)
  if #assigns > 0 then
    command = table.concat(assigns, " ") .. " " .. command
  end
  local ok, kind, code = os.execute(command)
  return shell.exit_code(ok, kind, code)
end

function shell.command_exists(name)
  local command_name = tostring(name or "")
  if command_name == "" then
    return false
  end
  local ok, kind, code = os.execute("command -v " .. shell.quote(command_name) .. " >/dev/null 2>&1")
  return shell.exit_code(ok, kind, code) == 0
end

return shell
