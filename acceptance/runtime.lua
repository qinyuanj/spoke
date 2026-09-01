-- Acceptance runtime: expands APS JSON IR into scenario executions and
-- dispatches each step to a project step handler.
--
-- Contract: .swarmforge/tools/Acceptance-Pipeline-Specification/
-- acceptance-generator.md ("Acceptance Runtime Contract" and "Step Handler
-- Contract"). Handlers are matched on step text only, never on the keyword, and
-- patterns capture placeholder *names* which the handler resolves against the
-- current example object through the step context.

local M = {}

-- Step context ---------------------------------------------------------------

local Context = {}
Context.__index = Context

-- Returns the example value for a placeholder name, failing the execution when
-- the example row does not carry that column.
function Context:value(name)
  local value = self.example[name]
  if type(value) ~= "string" then
    error(string.format("missing example value <%s>", tostring(name)), 0)
  end
  return value
end

-- Same as `value`, converted to a number. Example values are always strings in
-- the IR, so every numeric step has to convert.
function Context:number(name)
  local text = self:value(name)
  local number = tonumber(text)
  if not number then
    error(string.format("example value <%s> is not a number: %q", name, text), 0)
  end
  return number
end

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

-- Expands IR into scenario executions: one per example row, or a single
-- execution with an empty example object when the scenario has no examples.
-- Background steps are prepended to every execution.
function M.expand(ir)
  local background = ir.background or {}
  local executions = {}

  for _, scenario in ipairs(ir.scenarios or {}) do
    local examples = scenario.examples or {}
    if #examples == 0 then
      examples = { {} }
    end

    for index, example in ipairs(examples) do
      local steps = {}
      for _, step in ipairs(background) do
        steps[#steps + 1] = step
      end
      for _, step in ipairs(scenario.steps or {}) do
        steps[#steps + 1] = step
      end

      executions[#executions + 1] = {
        scenario = scenario.name,
        name = string.format("%s/example_%d", scenario.name, index),
        example = example,
        steps = steps,
      }
    end
  end

  return executions
end

-- Execution ------------------------------------------------------------------

local function match_handlers(registry, text)
  local matches = {}
  for _, entry in ipairs(registry.steps) do
    local found = { text:find(entry.pattern) }
    if found[1] then
      matches[#matches + 1] = { handler = entry.handler, captures = { table.unpack(found, 3) } }
    end
  end
  return matches
end

local function message_of(err)
  if type(err) == "table" then
    return tostring(err.msg or err.message or err)
  end
  return tostring(err)
end

local function run_step(registry, world, step, example)
  local matches = match_handlers(registry, step.text)
  if #matches == 0 then
    error(string.format("unsupported step: %q", step.text), 0)
  elseif #matches > 1 then
    error(string.format("ambiguous step: %q matched %d patterns", step.text, #matches), 0)
  end

  local context = setmetatable({ example = example, step = step }, Context)
  matches[1].handler(world, context, table.unpack(matches[1].captures))
end

local function build_world(registry)
  if not registry.world_factory then
    return {}
  end
  return registry.world_factory() or {}
end

local function run_execution(registry, execution)
  local built, world = pcall(build_world, registry)
  if not built then
    return string.format("world setup failed: %s", message_of(world))
  end

  local failure
  for _, step in ipairs(execution.steps) do
    local ok, err = pcall(run_step, registry, world, step, execution.example)
    if not ok then
      failure = string.format("step %q: %s", step.text, message_of(err))
      break
    end
  end

  if registry.teardown then
    local ok, err = pcall(registry.teardown, world)
    if not ok and not failure then
      failure = string.format("teardown failed: %s", message_of(err))
    end
  end

  return failure
end

-- Runs every scenario execution in the IR and returns a report. Executions are
-- independent: a failure fails only its own execution.
function M.run(ir, registry)
  local report = { feature = ir.name, executions = {}, passed = 0, failed = 0 }

  for _, execution in ipairs(M.expand(ir)) do
    local failure = run_execution(registry, execution)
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
