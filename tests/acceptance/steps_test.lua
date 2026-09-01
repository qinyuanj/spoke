-- Unit tests for the project step handlers: they must drive real spoke-lua
-- behavior, refuse steps whose preconditions are missing, and stay unambiguous.
local lu = require("luaunit")
local runtime = require("acceptance.runtime")
local steps = require("acceptance.steps")

local function step(text)
  return { keyword = "Given", text = text, parameters = {} }
end

local function feature_of(step_texts, examples)
  local scenario_steps = {}
  for _, text in ipairs(step_texts) do
    scenario_steps[#scenario_steps + 1] = step(text)
  end
  return {
    name = "Handlers",
    background = {},
    scenarios = { { name = "s", steps = scenario_steps, examples = examples or {} } },
  }
end

local function run(step_texts, examples)
  return runtime.run(feature_of(step_texts, examples), steps.registry())
end

TestAcceptanceStepsBehavior = {}

function TestAcceptanceStepsBehavior.test_effect_reruns_when_the_state_changes()
  local report = run({
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "an effect that observes the state",
    "the state is set to <new_value>",
    "the effect has run <expected_runs> times",
    "the effect last observed <expected_value>",
  }, { {
    state_name = "counter",
    initial_value = "0",
    new_value = "7",
    expected_runs = "2",
    expected_value = "7",
  } })

  lu.assertEquals(report.failed, 0, report.executions[1].message)
end

function TestAcceptanceStepsBehavior.test_wrong_run_count_fails_with_a_diagnostic()
  local report = run({
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "an effect that observes the state",
    "the effect has run <expected_runs> times",
  }, { {
    state_name = "counter",
    initial_value = "0",
    expected_runs = "5",
  } })

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "expected 5 effect runs but saw 1")
end

function TestAcceptanceStepsBehavior.test_memo_recomputes_only_when_the_value_changes()
  local unchanged = run({
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "a memo that doubles the state",
    "the state is set to <new_value>",
    "the memo value is <expected_memo>",
    "the memo has computed <expected_computes> times",
  }, { {
    state_name = "counter",
    initial_value = "4",
    new_value = "4",
    expected_memo = "8",
    expected_computes = "1",
  } })

  lu.assertEquals(unchanged.failed, 0, unchanged.executions[1].message)
end

function TestAcceptanceStepsBehavior.test_cleanup_is_logged_before_the_rerun()
  local report = run({
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "an effect that logs mount and cleanup",
    "the state is set to <new_value>",
    "the effect log is <expected_log>",
  }, { {
    state_name = "counter",
    initial_value = "0",
    new_value = "1",
    expected_log = "mount:0,cleanup:0,mount:1",
  } })

  lu.assertEquals(report.failed, 0, report.executions[1].message)
end

function TestAcceptanceStepsBehavior.test_disposing_the_tree_runs_the_cleanup()
  local report = run({
    "a spoke tree",
    "a state holding zero",
    "an effect that logs mount and cleanup",
    "the tree is disposed",
    "every mount has a matching cleanup",
  })

  lu.assertEquals(report.failed, 0, report.executions[1].message)
end

TestAcceptanceStepsGuards = {}

function TestAcceptanceStepsGuards.test_effect_without_a_state_fails()
  local report = run({ "a spoke tree", "an effect that observes the state" })

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "no state has been created yet")
end

function TestAcceptanceStepsGuards.test_effect_without_a_tree_fails()
  local report = run({ "a state holding zero", "an effect that observes the state" })

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "no spoke tree has been created yet")
end

function TestAcceptanceStepsGuards.test_memo_assertion_without_a_memo_fails()
  local report = run({ "a spoke tree", "the memo value is <expected_memo>" },
    { { expected_memo = "8" } })

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "no memo has been created yet")
end

TestAcceptanceStepsPatterns = {}

function TestAcceptanceStepsPatterns.test_every_pattern_is_anchored()
  for _, entry in ipairs(steps.registry().steps) do
    lu.assertEquals(entry.pattern:sub(1, 1), "^", entry.pattern)
    lu.assertEquals(entry.pattern:sub(-1), "$", entry.pattern)
  end
end

function TestAcceptanceStepsPatterns.test_each_feature_step_matches_exactly_one_handler()
  local registry = steps.registry()
  local texts = {
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "a state holding zero",
    "an effect that observes the state",
    "a memo that doubles the state",
    "an effect that logs mount and cleanup",
    "the state is set to <new_value>",
    "the tree is disposed",
    "the effect has run <expected_runs> times",
    "the effect last observed <expected_value>",
    "the memo value is <expected_memo>",
    "the memo has computed <expected_computes> times",
    "the effect log is <expected_log>",
    "every mount has a matching cleanup",
  }

  for _, text in ipairs(texts) do
    local matches = 0
    for _, entry in ipairs(registry.steps) do
      if text:find(entry.pattern) then
        matches = matches + 1
      end
    end
    lu.assertEquals(matches, 1, text)
  end
end
