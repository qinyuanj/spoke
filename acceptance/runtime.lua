-- Acceptance runtime: expands APS JSON IR into scenario executions and
-- dispatches each step to a project step handler.
--
-- Contract: .swarmforge/tools/Acceptance-Pipeline-Specification/
-- acceptance-generator.md ("Acceptance Runtime Contract" and "Step Handler
-- Contract"). Handlers are matched on step text only, never on the keyword, and
-- patterns capture placeholder *names* which the handler resolves against the
-- current example object through the step context.
--
-- Step dispatch and per-execution world handling live in
-- acceptance.runtime_exec.

local exec = require("acceptance.runtime_exec")

local M = {}

-- Registry -------------------------------------------------------------------

local Registry = {}
Registry.__index = Registry

-- Registers a handler for step text matching `pattern`. Captures in the pattern
-- are placeholder names, passed to the handler after the world and context.
function Registry:step(pattern, handler)
  if type(pattern) ~= "string" or not (pattern:sub(1, 1) == "^" and pattern:sub(-1) == "$") then
    error("acceptance: step pattern must be anchored with ^ and $", 0)
  end
  if type(handler) ~= "function" then
    error("acceptance: step handler must be a function", 0)
  end
  self.steps[#self.steps + 1] = { pattern = pattern, handler = handler }
  return self
end

-- Creates a step registry. `world_factory` builds the per-execution world and
-- `teardown` disposes it after the execution, pass or fail.
function M.registry(world_factory, teardown)
  return setmetatable({
    steps = {},
    world_factory = world_factory,
    teardown = teardown,
  }, Registry)
end

-- Expansion ------------------------------------------------------------------

local function steps_of(scenario, background)
  local steps = {}
  for _, step in ipairs(background) do
    steps[#steps + 1] = step
  end
  for _, step in ipairs(scenario.steps or {}) do
    steps[#steps + 1] = step
  end
  return steps
end

local function executions_of(scenario, background)
  local examples = scenario.examples or {}
  if #examples == 0 then
    examples = { {} }
  end
  local executions = {}
  for index, example in ipairs(examples) do
    executions[#executions + 1] = {
      scenario = scenario.name,
      name = string.format("%s/example_%d", scenario.name, index),
      example = example,
      steps = steps_of(scenario, background),
    }
  end
  return executions
end

-- Expands IR into scenario executions: one per example row, or a single
-- execution with an empty example object when the scenario has no examples.
-- Background steps are prepended to every execution.
function M.expand(ir)
  local background = ir.background or {}
  local executions = {}
  for _, scenario in ipairs(ir.scenarios or {}) do
    for _, execution in ipairs(executions_of(scenario, background)) do
      executions[#executions + 1] = execution
    end
  end
  return executions
end

-- Runs every scenario execution in the IR and returns a report. Executions are
-- independent: a failure fails only its own execution.
function M.run(ir, registry)
  local report = { feature = ir.name, executions = {}, passed = 0, failed = 0 }

  for _, execution in ipairs(M.expand(ir)) do
    local failure = exec.run_execution(registry, execution)
    report.executions[#report.executions + 1] = {
      name = execution.name,
      ok = failure == nil,
      message = failure,
    }
    if failure then
      report.failed = report.failed + 1
    else
      report.passed = report.passed + 1
    end
  end

  return report
end

return M
