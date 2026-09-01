-- Acceptance runtime execution: dispatches one scenario execution's steps to
-- the registered handlers under a per-execution world.
--
-- Contract: .swarmforge/tools/Acceptance-Pipeline-Specification/
-- acceptance-generator.md ("Step Handler Contract"). Handlers are matched on
-- step text only, never on the keyword, and patterns capture placeholder
-- *names* which the handler resolves against the current example object
-- through the step context.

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

-- Runs the execution's steps; returns the first failure message, or nil.
local function run_steps(registry, world, steps, example)
  for _, step in ipairs(steps) do
    local ok, err = pcall(run_step, registry, world, step, example)
    if not ok then
      return string.format("step %q: %s", step.text, message_of(err))
    end
  end
end

-- Runs the registry teardown; returns a failure message, or nil.
local function teardown_world(registry, world)
  if not registry.teardown then
    return nil
  end
  local ok, err = pcall(registry.teardown, world)
  if ok then
    return nil
  end
  return string.format("teardown failed: %s", message_of(err))
end

-- Runs one execution, reporting the first failure (world setup, step, or
-- teardown) as its message, or nil when everything passed.
function M.run_execution(registry, execution)
  local built, world = pcall(build_world, registry)
  if not built then
    return string.format("world setup failed: %s", message_of(world))
  end

  local failure = run_steps(registry, world, execution.steps, execution.example)
  local teardown_failure = teardown_world(registry, world)
  return failure or teardown_failure
end

return M
