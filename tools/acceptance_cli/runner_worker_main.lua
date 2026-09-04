-- Command-line composition root for the persistent APS runner-worker adapter.
-- The protocol module stays independently testable; this file supplies the
-- repository's Lua/tool-tree dependencies and owns process concerns.

local worker = require("tools.acceptance_cli.runner_worker")

local function production_dependencies()
  local bootstrap = require("tools.acceptance_cli.bootstrap")
  local ok, err = bootstrap()
  if not ok then
    return nil, err
  end

  local tool_path = require("foundation.tool_path")
  local lua54 = require("foundation.lua54")
  local assigns, assigns_err = tool_path.env_assigns()
  if not assigns then
    return nil, assigns_err
  end
  local lua_bin, bin_err = lua54.current_or_detect()
  if not lua_bin then
    return nil, bin_err
  end

  return {
    json = require("acceptance4lua.json"),
    runner = require("acceptance4lua.runner"),
    lua_bin = lua_bin,
    lua_path = assigns.LUA_PATH,
  }
end

local function usage()
  return table.concat({
    "Usage: acceptance-runner-worker",
    "",
    "Read APS runner-worker JSON jobs from stdin and write one JSON result per line.",
    "",
  }, "\n")
end

local function main(args)
  args = args or {}
  for _, value in ipairs(args) do
    if value == "--help" or value == "-h" then
      io.write(usage())
      return 0
    end
  end
  if #args > 0 then
    io.stderr:write(usage(), "unknown option: ", tostring(args[1]), "\n")
    return 2
  end

  local deps, err = production_dependencies()
  if not deps then
    io.stderr:write(tostring(err), "\n")
    return 1
  end

  local ok, stream_err = worker.run_stream(io.stdin, io.stdout, deps)
  if not ok then
    io.stderr:write(tostring(stream_err), "\n")
    return 1
  end
  return 0
end

local function normalized_path(path)
  return tostring(path or ""):gsub("\\", "/"):gsub("^./", "")
end

local source_path = normalized_path((debug.getinfo(1, "S").source or ""):gsub("^@", ""))
if arg ~= nil and normalized_path(arg[0]) == source_path then
  os.exit(main(arg))
end
