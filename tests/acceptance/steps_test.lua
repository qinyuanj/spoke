-- Unit tests for the project step handlers under the acceptance4lua protocol.
--
-- The acceptance4lua runtime dispatches by exact step text: handlers() returns
-- a map from the IR step text (placeholders included) to
-- function(world, example, step, resolved_text). These tests drive that shape
-- directly against real spoke-lua behavior; the dispatch itself is covered by
-- the acceptance pipeline run (see tools/packages/acceptance/cli.lua).

local lu = require("luaunit")
local steps = require("acceptance.steps")

local function resolve(text, example)
  return (tostring(text):gsub("<([^<>]+)>", function(name)
    return tostring(example[name])
  end))
end

-- Runs the given step texts against one world, exactly the way the
-- acceptance4lua runtime would, and returns the world.
local function run_with_world(world, step_texts, example)
  local handlers = steps.handlers()
  example = example or {}
  for _, text in ipairs(step_texts) do
    local handler = handlers[text]
    lu.assertNotNil(handler, "no handler registered for step: " .. text)
    handler(world, example, { text = text }, resolve(text, example))
  end
  return world
end

-- Runs the given step texts against one fresh world.
local function run(step_texts, example)
  return run_with_world({}, step_texts, example)
end

TestAcceptanceStepsProtocol = {}

function TestAcceptanceStepsProtocol.test_all_feature_step_texts_have_handlers()
  local handlers = steps.handlers()
  local feature_steps = {
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "a state named counter holding <initial_value>",
    "a state holding zero",
    "the state is named <expected_state_name>",
    "the state initially holds <expected_initial_value>",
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
    "the repository is distributed as a library",
    "the path <removed_path> does not exist",
    "the removed path is <expected_removed_path>",
    "the library facade is loaded",
    "src.spoke is loaded",
  }
  for _, text in ipairs(feature_steps) do
    lu.assertNotNil(handlers[text], "no handler registered for step: " .. text)
  end
end

TestAcceptanceStepsBehavior = {}

function TestAcceptanceStepsBehavior.test_effect_reruns_when_the_state_changes()
  local steps_list = {
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "the state is named <expected_state_name>",
    "the state initially holds <expected_initial_value>",
    "an effect that observes the state",
    "the state is set to <new_value>",
    "the effect has run <expected_runs> times",
    "the effect last observed <expected_value>",
  }
  run(steps_list, {
    state_name = "counter",
    initial_value = "0",
    expected_state_name = "counter",
    expected_initial_value = "0",
    new_value = "7",
    expected_runs = "2",
    expected_value = "7",
  })
end

function TestAcceptanceStepsBehavior.test_effect_does_not_rerun_when_set_to_same_value()
  local steps_list = {
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "an effect that observes the state",
    "the state is set to <new_value>",
    "the effect has run <expected_runs> times",
    "the effect last observed <expected_value>",
  }
  run(steps_list, {
    state_name = "counter",
    initial_value = "3",
    new_value = "3",
    expected_runs = "1",
    expected_value = "3",
  })
end

function TestAcceptanceStepsBehavior.test_wrong_run_count_fails_with_a_diagnostic()
  local steps_list = {
    "a spoke tree",
    "a state named <state_name> holding <initial_value>",
    "an effect that observes the state",
    "the state is set to <new_value>",
    "the effect has run <expected_runs> times",
  }
  lu.assertErrorMsgContains("expected 3 effect runs but saw 2", function()
    run(steps_list, {
      state_name = "counter",
      initial_value = "0",
      new_value = "7",
      expected_runs = "3",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_missing_state_precondition_fails()
  lu.assertErrorMsgContains("no state has been created yet", function()
    run({ "a spoke tree", "the state is set to <new_value>" }, { new_value = "1" })
  end)
end

function TestAcceptanceStepsBehavior.test_missing_tree_precondition_fails()
  lu.assertErrorMsgContains("no spoke tree has been created yet", function()
    run({
      "a state named <state_name> holding <initial_value>",
      "an effect that observes the state",
    }, {
      state_name = "counter",
      initial_value = "1",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_state_holding_zero_uses_the_expected_state()
  local world = run({ "a state holding zero" })
  lu.assertEquals(world.state.name, "counter")
  lu.assertEquals(world.state:now(), 0)
end

function TestAcceptanceStepsBehavior.test_state_step_rejects_a_missing_name_or_value()
  lu.assertErrorMsgContains("cannot parse state step from:", function()
    run({
      "a state named <state_name> holding <initial_value>",
    }, {
      state_name = "",
      initial_value = "1",
    })
  end)
  lu.assertErrorMsgContains("cannot parse state step from:", function()
    run({
      "a state named <state_name> holding <initial_value>",
    }, {
      state_name = "counter",
      initial_value = "",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_wrong_state_name_fails_with_a_diagnostic()
  lu.assertErrorMsgContains("expected state name expected but saw counter", function()
    run({
      "a spoke tree",
      "a state named counter holding <initial_value>",
      "the state is named <expected_state_name>",
    }, {
      initial_value = "1",
      expected_state_name = "expected",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_wrong_initial_state_fails_with_a_diagnostic()
  lu.assertErrorMsgContains("expected initial state value 2 but saw 1", function()
    run({
      "a spoke tree",
      "a state named counter holding <initial_value>",
      "the state initially holds <expected_initial_value>",
    }, {
      initial_value = "1",
      expected_initial_value = "2",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_memo_recomputes_only_when_dependency_changes()
  local steps_list = {
    "a spoke tree",
    "a state named counter holding <initial_value>",
    "the state initially holds <expected_initial_value>",
    "a memo that doubles the state",
    "the state is set to <new_value>",
    "the memo value is <expected_memo>",
    "the memo has computed <expected_computes> times",
  }
  run(steps_list, {
    initial_value = "2",
    expected_initial_value = "2",
    new_value = "5",
    expected_memo = "10",
    expected_computes = "2",
  })
  run(steps_list, {
    initial_value = "4",
    expected_initial_value = "4",
    new_value = "4",
    expected_memo = "8",
    expected_computes = "1",
  })
end

function TestAcceptanceStepsBehavior.test_cleanup_runs_before_the_effect_reruns()
  local steps_list = {
    "a spoke tree",
    "a state named counter holding <initial_value>",
    "an effect that logs mount and cleanup",
    "the state is set to <new_value>",
    "the effect log is <expected_log>",
  }
  run(steps_list, {
    initial_value = "0",
    new_value = "1",
    expected_log = "mount:0,cleanup:0,mount:1",
  })
  run(steps_list, {
    initial_value = "5",
    new_value = "5",
    expected_log = "mount:5",
  })
end

function TestAcceptanceStepsBehavior.test_disposing_the_tree_cleans_up_its_effects()
  run({
    "a spoke tree",
    "a state holding zero",
    "an effect that logs mount and cleanup",
    "the tree is disposed",
    "every mount has a matching cleanup",
  })
end

function TestAcceptanceStepsBehavior.test_count_steps_require_an_explicit_run_or_computation()
  run({ "the effect has run <expected_runs> times" }, { expected_runs = "0" })
  run({ "the memo has computed <expected_computes> times" }, { expected_computes = "0" })
end

function TestAcceptanceStepsBehavior.test_wrong_last_observed_value_fails_with_a_diagnostic()
  lu.assertErrorMsgContains("expected last observed 2 but saw 1", function()
    run({
      "a spoke tree",
      "a state named counter holding <initial_value>",
      "an effect that observes the state",
      "the effect last observed <expected_value>",
    }, {
      initial_value = "1",
      expected_value = "2",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_memo_value_requires_a_memo()
  lu.assertErrorMsgContains("no memo has been created yet", function()
    run({
      "a spoke tree",
      "the memo value is <expected_memo>",
    }, { expected_memo = "1" })
  end)
end

function TestAcceptanceStepsBehavior.test_wrong_memo_value_fails_with_a_diagnostic()
  lu.assertErrorMsgContains("expected memo value 3 but saw 2", function()
    run({
      "a spoke tree",
      "a state named counter holding <initial_value>",
      "a memo that doubles the state",
      "the memo value is <expected_memo>",
    }, {
      initial_value = "1",
      expected_memo = "3",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_wrong_memo_computation_count_fails_with_a_diagnostic()
  lu.assertErrorMsgContains("memo computations", function()
    run({
      "a spoke tree",
      "a state named counter holding <initial_value>",
      "a memo that doubles the state",
      "the memo has computed <expected_computes> times",
    }, {
      initial_value = "1",
      expected_computes = "3",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_wrong_effect_log_fails_with_a_diagnostic()
  lu.assertErrorMsgContains("expected effect log", function()
    run({
      "a spoke tree",
      "a state holding zero",
      "an effect that logs mount and cleanup",
      "the effect log is <expected_log>",
    }, { expected_log = "wrong" })
  end)
end

function TestAcceptanceStepsBehavior.test_cleanup_validation_requires_a_mount()
  lu.assertErrorMsgContains("the effect never mounted", function()
    run_with_world({}, { "every mount has a matching cleanup" })
  end)
end

function TestAcceptanceStepsBehavior.test_cleanup_validation_reports_unmatched_cleanup()
  lu.assertErrorMsgContentEquals("1 mounts but 2 cleanups: mount:0,cleanup:0,cleanup:1", function()
    run_with_world({
      log = { "mount:0", "cleanup:0", "cleanup:1" },
    }, { "every mount has a matching cleanup" })
  end)
end

function TestAcceptanceStepsBehavior.test_both_state_step_shapes_register_a_handler()
  local shapes = {
    { text = "a state named <state_name> holding <initial_value>", example = { state_name = "counter", initial_value = "1" } },
    { text = "a state named counter holding <initial_value>", example = { initial_value = "1" } },
  }
  for _, shape in ipairs(shapes) do
    local world = run({ "a spoke tree", shape.text }, shape.example)
    lu.assertEquals(world.state:now(), 1)
  end
end

function TestAcceptanceStepsBehavior.test_path_absence_step_accepts_missing_and_rejects_existing()
  -- Steps resolve paths from the repository root, which is the working
  -- directory of both the unit suite and the acceptance runner.
  run({
    "the repository is distributed as a library",
    "the path <removed_path> does not exist",
    "the removed path is <expected_removed_path>",
  }, {
    removed_path = "__no_such_path_xyz__",
    expected_removed_path = "__no_such_path_xyz__",
  })
  lu.assertErrorMsgContains("expected the path src to not exist", function()
    run({
      "the repository is distributed as a library",
      "the path <removed_path> does not exist",
      "the removed path is <expected_removed_path>",
    }, {
      removed_path = "src",
      expected_removed_path = "src",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_path_absence_step_requires_library_mode()
  lu.assertErrorMsgContains("the repository is not in library mode", function()
    run({
      "the path <removed_path> does not exist",
      "the removed path is <expected_removed_path>",
    }, {
      removed_path = "__no_such_path_xyz__",
      expected_removed_path = "__no_such_path_xyz__",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_removed_path_must_match_the_expected_example()
  lu.assertErrorMsgContains("expected removed path other but saw examples", function()
    run({
      "the repository is distributed as a library",
      "the path <removed_path> does not exist",
      "the removed path is <expected_removed_path>",
    }, {
      removed_path = "examples",
      expected_removed_path = "other",
    })
  end)
end

function TestAcceptanceStepsBehavior.test_facade_load_steps_expose_src_spoke()
  local world = run({
    "the library facade is loaded",
    "src.spoke is loaded",
  })
  lu.assertIs(world.facade, require("src.spoke"))
end

function TestAcceptanceStepsBehavior.test_src_spoke_step_fails_without_the_facade_load_step()
  lu.assertErrorMsgContains("the library facade has not been loaded", function()
    run({ "src.spoke is loaded" })
  end)
end
