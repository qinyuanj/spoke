-- Unit tests for the acceptance command-line entry points: argument handling,
-- exit codes (0 ok, 1 error, 2 usage), and reporting.
local lu = require("luaunit")
local generate_cli = require("acceptance.generate_cli")
local json = require("acceptance.json")
local run_cli = require("acceptance.run_cli")

local WORKDIR = "tmp/cli_test"

local SAMPLE_IR = json.encode({
  name = "CLI sample",
  background = {},
  scenarios = {
    {
      name = "passing",
      steps = {
        { keyword = "Given", text = "a spoke tree", parameters = {} },
        { keyword = "Given", text = "a state holding zero", parameters = {} },
      },
      examples = {},
    },
  },
}, { indent = true })

local function fresh_dir(name)
  local path = WORKDIR .. "/" .. name
  os.execute("rm -rf " .. path)
  os.execute("mkdir -p " .. path)
  return path
end

local function write_file(path, text)
  local handle = assert(io.open(path, "wb"))
  handle:write(text)
  handle:close()
end

local function collector()
  local lines = {}
  return lines, function(text)
    lines[#lines + 1] = text
  end
end

TestAcceptanceGenerateCli = {}

function TestAcceptanceGenerateCli.test_wrong_argument_count_is_a_usage_error()
  local _, write = collector()
  lu.assertEquals(generate_cli.main({}, write), 2)
  lu.assertEquals(generate_cli.main({ "only-one" }, write), 2)
  lu.assertEquals(generate_cli.main({ "a", "b", "c" }, write), 2)
end

function TestAcceptanceGenerateCli.test_usage_error_explains_the_command_shape()
  local lines, write = collector()
  generate_cli.main({}, write)
  lu.assertStrContains(table.concat(lines), "<json-ir> <generated-test-output>")
end

function TestAcceptanceGenerateCli.test_unreadable_ir_is_an_error()
  local lines, write = collector()
  local dir = fresh_dir("missing_ir")

  lu.assertEquals(generate_cli.main({ dir .. "/absent.json", dir .. "/out" }, write), 1)
  lu.assertStrContains(table.concat(lines), "absent.json")
end

function TestAcceptanceGenerateCli.test_successful_generation_exits_zero()
  local dir = fresh_dir("ok")
  write_file(dir .. "/cli_sample.json", SAMPLE_IR)
  local lines, write = collector()

  lu.assertEquals(generate_cli.main({ dir .. "/cli_sample.json", dir .. "/generated" }, write), 0)
  lu.assertStrContains(table.concat(lines), "features-cli-sample-feature_acceptance_test.lua")
end

TestAcceptanceRunCli = {}

local function generated_dir(name, ir_text)
  local dir = fresh_dir(name)
  write_file(dir .. "/cli_sample.json", ir_text or SAMPLE_IR)
  local out = dir .. "/generated"
  assert(generate_cli.main({ dir .. "/cli_sample.json", out }, function() end) == 0)
  return out
end

function TestAcceptanceRunCli.test_wrong_argument_count_is_a_usage_error()
  local _, write = collector()
  lu.assertEquals(run_cli.main({}, write), 2)
  lu.assertEquals(run_cli.main({ "a", "b" }, write), 2)
end

function TestAcceptanceRunCli.test_missing_generated_tests_is_an_error()
  local _, write = collector()
  lu.assertEquals(run_cli.main({ fresh_dir("empty") }, write), 1)
end

function TestAcceptanceRunCli.test_passing_generated_tests_exit_zero()
  local lines, write = collector()

  lu.assertEquals(run_cli.main({ generated_dir("passing") }, write), 0)
  local output = table.concat(lines)
  lu.assertStrContains(output, "CLI sample")
  lu.assertStrContains(output, "1 passed")
  lu.assertStrContains(output, "0 failed")
end

function TestAcceptanceRunCli.test_failing_generated_tests_exit_one()
  local failing = SAMPLE_IR:gsub("a state holding zero", "a step nobody handles")
  local lines, write = collector()

  lu.assertEquals(run_cli.main({ generated_dir("failing", failing) }, write), 1)
  lu.assertStrContains(table.concat(lines), "unsupported step")
end

function TestAcceptanceRunCli.test_reports_each_scenario_execution_name()
  local lines, write = collector()
  run_cli.main({ generated_dir("names") }, write)
  lu.assertStrContains(table.concat(lines), "passing/example_1")
end
