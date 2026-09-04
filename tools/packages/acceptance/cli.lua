-- packages/acceptance/cli.lua — acceptance command.
--
-- Pipeline: features/*.feature -> gherkin-parser -> JSON IR
--        -> acceptance generator -> generated tests
--        -> generated tests run against the project.

local forward = require("foundation.forward")
local shell = require("foundation.shell")

local M = {}

local IR_DIR = "tmp/acceptance/ir"
local GENERATED_DIR = "acceptance/generated"

function M.usage()
  return table.concat({
    "Usage: lua tools/cli.lua acceptance [feature]",
    "",
    "Acceptance suite: parse features/*.feature, regenerate gitignored",
    "entrypoints under acceptance/generated/, then run them.",
    "Pass a file stem (e.g. reactive_core) to run one feature.",
    "",
  }, "\n") .. "\n"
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
  if not shell.command_exists("gherkin-parser") then
    io.stderr:write("error: gherkin-parser not on PATH; install the APS tool with 'swarm_tool.sh ensure gherkin-parser'\n")
    return 1
  end

  local stem = args[1]
  local features, err = list_features(stem)
  if not features then
    io.stderr:write(err .. "\n")
    return 1
  end

  shell.exec({ "rm", "-rf", IR_DIR, GENERATED_DIR })
  shell.exec({ "mkdir", "-p", IR_DIR })

  local generate_cli = require("acceptance.generate_cli")
  for _, feature in ipairs(features) do
    local ir_path = IR_DIR .. "/" .. basename_stem(feature) .. ".json"
    local code = shell.exec({ "gherkin-parser", feature, ir_path })
    if code ~= 0 then
      return code
    end
    code = generate_cli.main({ ir_path, GENERATED_DIR })
    if code ~= 0 then
      return code
    end
  end

  return require("acceptance.run_cli").main({ GENERATED_DIR })
end

function M.main(args, env)
  return forward.with_help(M.usage, args, run_acceptance)
end

return M
