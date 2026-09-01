-- Unit tests for the acceptance runtime: scenario expansion and step dispatch.
local lu = require("luaunit")
local runtime = require("acceptance.runtime")

local function ir_with(scenarios, background)
  return { name = "Feature", background = background or {}, scenarios = scenarios }
end

local function step(keyword, text, parameters)
  return { keyword = keyword, text = text, parameters = parameters or {} }
end

TestAcceptanceRuntimeExpand = {}

function TestAcceptanceRuntimeExpand.test_scenario_without_examples_runs_once()
  local executions = runtime.expand(ir_with({
    { name = "plain", steps = { step("Given", "a thing") }, examples = {} },
  }))

  lu.assertEquals(#executions, 1)
  lu.assertEquals(executions[1].name, "plain/example_1")
  lu.assertEquals(executions[1].example, {})
end

function TestAcceptanceRuntimeExpand.test_missing_examples_field_runs_once()
  local executions = runtime.expand(ir_with({
    { name = "plain", steps = { step("Given", "a thing") } },
  }))

  lu.assertEquals(#executions, 1)
end

function TestAcceptanceRuntimeExpand.test_one_execution_per_example_row()
  local executions = runtime.expand(ir_with({
    {
      name = "outlined",
      steps = { step("Then", "the result is <result>", { "result" }) },
      examples = { { result = "1" }, { result = "2" } },
    },
  }))

  lu.assertEquals(#executions, 2)
  lu.assertEquals(executions[1].name, "outlined/example_1")
  lu.assertEquals(executions[2].name, "outlined/example_2")
  lu.assertEquals(executions[1].example.result, "1")
  lu.assertEquals(executions[2].example.result, "2")
end

function TestAcceptanceRuntimeExpand.test_background_steps_precede_scenario_steps()
  local executions = runtime.expand(ir_with({
    { name = "s", steps = { step("When", "act") }, examples = { {}, {} } },
  }, { step("Given", "setup") }))

  for _, execution in ipairs(executions) do
    lu.assertEquals(#execution.steps, 2)
    lu.assertEquals(execution.steps[1].text, "setup")
    lu.assertEquals(execution.steps[2].text, "act")
  end
end

function TestAcceptanceRuntimeExpand.test_preserves_scenario_order()
  local executions = runtime.expand(ir_with({
    { name = "first", steps = {}, examples = {} },
    { name = "second", steps = {}, examples = {} },
  }))

  lu.assertEquals(executions[1].scenario, "first")
  lu.assertEquals(executions[2].scenario, "second")
end

TestAcceptanceRuntimeRegistry = {}

function TestAcceptanceRuntimeRegistry.test_step_requires_anchored_pattern()
  local registry = runtime.registry()
  lu.assertErrorMsgContains("anchored", registry.step, registry, "a thing", print)
end

function TestAcceptanceRuntimeRegistry.test_step_requires_a_function()
  local registry = runtime.registry()
  lu.assertErrorMsgContains("function", registry.step, registry, "^a thing$", "nope")
end

TestAcceptanceRuntimeRun = {}

local function registry_with(pattern, handler)
  local registry = runtime.registry()
  registry:step(pattern, handler)
  return registry
end

function TestAcceptanceRuntimeRun.test_runs_steps_in_order()
  local seen = {}
  local registry = runtime.registry()
  registry:step("^setup$", function() seen[#seen + 1] = "setup" end)
  registry:step("^act$", function() seen[#seen + 1] = "act" end)

  local report = runtime.run(ir_with({
    { name = "s", steps = { step("When", "act") }, examples = {} },
  }, { step("Given", "setup") }), registry)

  lu.assertEquals(seen, { "setup", "act" })
  lu.assertEquals(report.passed, 1)
  lu.assertEquals(report.failed, 0)
  lu.assertTrue(report.executions[1].ok)
end

function TestAcceptanceRuntimeRun.test_step_text_matches_regardless_of_keyword()
  local calls = 0
  local registry = registry_with("^act$", function() calls = calls + 1 end)

  runtime.run(ir_with({
    { name = "s", steps = { step("When", "act"), step("And", "act") }, examples = {} },
  }), registry)

  lu.assertEquals(calls, 2)
end

function TestAcceptanceRuntimeRun.test_world_is_shared_within_one_execution()
  local registry = runtime.registry()
  registry:step("^remember$", function(world) world.value = 42 end)
  registry:step("^recall$", function(world)
    assert(world.value == 42, "world did not carry over")
  end)

  local report = runtime.run(ir_with({
    { name = "s", steps = { step("Given", "remember"), step("Then", "recall") }, examples = {} },
  }), registry)

  lu.assertEquals(report.failed, 0)
end

function TestAcceptanceRuntimeRun.test_each_execution_gets_a_fresh_world()
  local registry = runtime.registry()
  registry:step("^count$", function(world)
    world.runs = (world.runs or 0) + 1
    assert(world.runs == 1, "world leaked between executions")
  end)

  local report = runtime.run(ir_with({
    { name = "s", steps = { step("Given", "count") }, examples = { {}, {} } },
  }), registry)

  lu.assertEquals(report.passed, 2)
  lu.assertEquals(report.failed, 0)
end

function TestAcceptanceRuntimeRun.test_unsupported_step_fails_the_execution()
  local report = runtime.run(ir_with({
    { name = "s", steps = { step("Given", "nothing handles this") }, examples = {} },
  }), runtime.registry())

  lu.assertEquals(report.failed, 1)
  lu.assertFalse(report.executions[1].ok)
  lu.assertStrContains(report.executions[1].message, "unsupported step")
  lu.assertStrContains(report.executions[1].message, "nothing handles this")
end

function TestAcceptanceRuntimeRun.test_failure_stops_later_steps_in_that_execution()
  local ran_after = false
  local registry = runtime.registry()
  registry:step("^later$", function() ran_after = true end)

  runtime.run(ir_with({
    { name = "s", steps = { step("Given", "unknown"), step("Then", "later") }, examples = {} },
  }), registry)

  lu.assertFalse(ran_after)
end

function TestAcceptanceRuntimeRun.test_ambiguous_step_fails_the_execution()
  local registry = runtime.registry()
  registry:step("^the value is <(%w+)>$", function() end)
  registry:step("^the value is <(.+)>$", function() end)

  local report = runtime.run(ir_with({
    { name = "s", steps = { step("Then", "the value is <x>", { "x" }) }, examples = { { x = "1" } } },
  }), registry)

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "ambiguous step")
end

function TestAcceptanceRuntimeRun.test_captured_placeholder_name_resolves_to_example_value()
  local seen
  local registry = registry_with("^the value is <(%w+)>$", function(_, ctx, key)
    seen = ctx:value(key)
  end)

  local report = runtime.run(ir_with({
    {
      name = "s",
      steps = { step("Then", "the value is <amount>", { "amount" }) },
      examples = { { amount = "7" } },
    },
  }), registry)

  lu.assertEquals(report.failed, 0)
  lu.assertEquals(seen, "7")
end

function TestAcceptanceRuntimeRun.test_missing_example_value_fails_the_execution()
  local registry = registry_with("^the value is <(%w+)>$", function(_, ctx, key)
    return ctx:value(key)
  end)

  local report = runtime.run(ir_with({
    {
      name = "s",
      steps = { step("Then", "the value is <amount>", { "amount" }) },
      examples = { { other = "7" } },
    },
  }), registry)

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "missing example value")
  lu.assertStrContains(report.executions[1].message, "amount")
end

function TestAcceptanceRuntimeRun.test_number_conversion_rejects_non_numeric_values()
  local registry = registry_with("^the count is <(%w+)>$", function(_, ctx, key)
    return ctx:number(key)
  end)

  local report = runtime.run(ir_with({
    {
      name = "s",
      steps = { step("Then", "the count is <count>", { "count" }) },
      examples = { { count = "abc" } },
    },
  }), registry)

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "not a number")
end

function TestAcceptanceRuntimeRun.test_number_conversion_returns_a_number()
  local seen
  local registry = registry_with("^the count is <(%w+)>$", function(_, ctx, key)
    seen = ctx:number(key)
  end)

  runtime.run(ir_with({
    {
      name = "s",
      steps = { step("Then", "the count is <count>", { "count" }) },
      examples = { { count = "12" } },
    },
  }), registry)

  lu.assertEquals(seen, 12)
end

function TestAcceptanceRuntimeRun.test_handler_assertion_failure_is_reported()
  local registry = registry_with("^it holds$", function()
    error("expected 1 but got 2", 0)
  end)

  local report = runtime.run(ir_with({
    { name = "s", steps = { step("Then", "it holds") }, examples = {} },
  }), registry)

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "expected 1 but got 2")
  lu.assertStrContains(report.executions[1].message, "it holds")
end

function TestAcceptanceRuntimeRun.test_one_failing_execution_does_not_stop_the_others()
  local registry = registry_with("^value <(%w+)> is small$", function(_, ctx, key)
    assert(ctx:number(key) < 10, "value too large")
  end)

  local report = runtime.run(ir_with({
    {
      name = "s",
      steps = { step("Then", "value <n> is small", { "n" }) },
      examples = { { n = "1" }, { n = "99" }, { n = "2" } },
    },
  }), registry)

  lu.assertEquals(report.passed, 2)
  lu.assertEquals(report.failed, 1)
  lu.assertFalse(report.executions[2].ok)
end

function TestAcceptanceRuntimeRun.test_report_carries_the_feature_name()
  local report = runtime.run(ir_with({}), runtime.registry())
  lu.assertEquals(report.feature, "Feature")
end

function TestAcceptanceRuntimeRun.test_world_factory_builds_the_world()
  local registry = runtime.registry(function() return { seeded = true } end)
  local seeded
  registry:step("^check$", function(world) seeded = world.seeded end)

  runtime.run(ir_with({
    { name = "s", steps = { step("Given", "check") }, examples = {} },
  }), registry)

  lu.assertTrue(seeded)
end

function TestAcceptanceRuntimeRun.test_world_factory_failure_fails_only_that_execution()
  local built, torn = 0, 0
  local registry = runtime.registry(function()
    built = built + 1
    if built == 1 then
      error("cannot build the world", 0)
    end
    return {}
  end, function() torn = torn + 1 end)
  registry:step("^check$", function() end)

  local report = runtime.run(ir_with({
    { name = "s", steps = { step("Given", "check") }, examples = { {}, {} } },
  }), registry)

  lu.assertEquals(report.failed, 1)
  lu.assertEquals(report.passed, 1)
  lu.assertStrContains(report.executions[1].message, "cannot build the world")
  lu.assertTrue(report.executions[2].ok)
  lu.assertEquals(torn, 1, "teardown ran for an execution whose world was never built")
end

function TestAcceptanceRuntimeRun.test_teardown_failure_is_reported()
  local registry = runtime.registry(nil, function() error("cannot dispose", 0) end)
  registry:step("^check$", function() end)

  local report = runtime.run(ir_with({
    { name = "s", steps = { step("Given", "check") }, examples = {} },
  }), registry)

  lu.assertEquals(report.failed, 1)
  lu.assertStrContains(report.executions[1].message, "teardown failed")
  lu.assertStrContains(report.executions[1].message, "cannot dispose")
end

function TestAcceptanceRuntimeRun.test_teardown_runs_after_each_execution()
  local torn = 0
  local registry = runtime.registry(nil, function() torn = torn + 1 end)
  registry:step("^boom$", function() error("nope", 0) end)

  runtime.run(ir_with({
    { name = "s", steps = { step("Given", "boom") }, examples = { {}, {} } },
  }), registry)

  lu.assertEquals(torn, 2)
end
