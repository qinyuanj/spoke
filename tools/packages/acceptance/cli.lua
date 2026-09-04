-- packages/acceptance/cli.lua — acceptance command.
--
-- Pipeline: features/*.feature -> acceptance4lua gherkin-parser (zh-CN aware)
--        -> acceptance4lua generator -> generated entrypoints
--        -> acceptance4lua runner executes each generated entrypoint.
-- Generated entrypoints stay gitignored under acceptance/generated/.

local forward = require("foundation.forward")
local lua54 = require("foundation.lua54")
local shell = require("foundation.shell")
local tool_path = require("foundation.tool_path")

local M = {}

local IR_DIR = "tmp/acceptance/ir"
local GENERATED_DIR = "acceptance/generated"
local STEPS_MODULE = "acceptance.steps"

function M.usage()
  return table.concat({
    "Usage: lua tools/cli.lua acceptance [feature]",
    "",
    "Acceptance suite: parse features/*.feature with the acceptance4lua parser,",
    "regenerate entrypoints under acceptance/generated/, then run them.",
    "Pass a file stem (e.g. reactive_core) to run one feature.",
    "",
  }, "\n") .. "\n"
end

-- Puts the tool tree on the Lua path and loads the acceptance4lua modules the
-- lane needs. Returns (parser, assigns) or nil plus an error.
local function load_pipeline()
  local assigns, err = tool_path.env_assigns()
  if not assigns then
    return nil, err
  end
  package.path = assigns.LUA_PATH .. ";" .. package.path
  local ok, parser = pcall(require, "acceptance4lua.gherkin_parser")
  if not ok then
    return nil, "error: acceptance4lua not found in the tool tree; install it per docs/toolchain.md"
  end
  return parser, assigns
end

local function list_features(stem)
  if stem then
    local path = "features/" .. stem .. ".feature"
    local handle = io.open(path, "rb")
    if not handle then
      return nil, "error: no such feature file: " .. path
    end
    handle:close()
    return { path }
  end

  local files = {}
  local pipe = io.popen("find features -maxdepth 1 -name '*.feature' 2>/dev/null")
  if pipe then
    for line in pipe:lines() do
      files[#files + 1] = line
    end
    pipe:close()
  end
  table.sort(files)
  if #files == 0 then
    return nil, "error: no feature files found under features/"
  end
  return files
end

local function basename_stem(path)
  local name = path:match("([^/]+)$") or path
  return name:gsub("%.feature$", "")
end

local function run_acceptance(args)
  local parser, assigns = load_pipeline()
  if not parser then
    io.stderr:write(tostring(assigns) .. "\n")
    return 1
  end

  local stem = args[1]
  local features, err = list_features(stem)
  if not features then
    io.stderr:write(err .. "\n")
    return 1
  end

  local lua_bin, bin_err = lua54.current_or_detect()
  if not lua_bin then
    io.stderr:write(bin_err .. "\n")
    return 1
  end

  local generator = require("acceptance4lua.generator")
  local runner = require("acceptance4lua.runner")

  shell.exec({ "rm", "-rf", IR_DIR, GENERATED_DIR })
  shell.exec({ "mkdir", "-p", IR_DIR })

  local passed, failed = 0, 0
  for _, feature in ipairs(features) do
    local name = basename_stem(feature)
    local ir_path = IR_DIR .. "/" .. name .. ".json"
    local spec_path = GENERATED_DIR .. "/" .. name .. "_acceptance_test.lua"

    local ok, parse_err = parser.write_json_file(feature, ir_path)
    if not ok then
      io.stderr:write(tostring(parse_err) .. "\n")
      return 1
    end
    ok, parse_err = generator.generate_file(ir_path, spec_path, { steps_module = STEPS_MODULE })
    if not ok then
      io.stderr:write(tostring(parse_err) .. "\n")
      return 1
    end

    local result = runner.run_generated(spec_path, {
      lua_bin = lua_bin,
      lua_path = assigns.LUA_PATH,
    })
    io.write(result.output)
    if result.error ~= nil and result.error ~= "" then
      io.stderr:write("error: " .. result.error .. "\n")
      return 1
    end
    if result.passed then
      passed = passed + 1
    else
      failed = failed + 1
    end
  end

  io.write(string.format("%d features passed, %d failed\n", passed, failed))
  return failed == 0 and 0 or 1
end

function M.main(args, env)
  return forward.with_help(M.usage, args, run_acceptance)
end

return M
