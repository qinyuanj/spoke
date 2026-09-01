-- Project step handlers: connect Gherkin step text in features/ to spoke-lua
-- behavior.
--
-- Patterns capture placeholder *names* (`<state_name>`), and the handler reads
-- the value for that name from the current example row. Repeated step shapes
-- that differ only by example values share one handler; a separate literal
-- handler is used only where the wording means genuinely different behavior.

local Dock = require("src.spoke.runtime.dock")
local Effect = require("src.spoke.reactive.effect")
local LambdaEpoch = require("src.spoke.runtime.lambda_epoch")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local State = require("src.spoke.reactive.state")
local runtime = require("acceptance.runtime")

local M = {}

local function new_world()
  return { effect_runs = 0, memo_computes = 0, log = {} }
end

local function dispose_world(world)
  if world.tree then
    world.tree:dispose()
    world.tree = nil
  end
end

local function require_state(world)
  assert(world.state, "no state has been created yet")
  return world.state
end

local function attach(world, key, epoch)
  assert(world.dock, "no spoke tree has been created yet")
  world.dock:call(key, epoch)
end

-- Every observing step mounts one named Effect over the world's state, under
-- the world's dock. The block receives the effect scope and that state.
local function attach_state_effect(world, name, block)
  local state = require_state(world)
  attach(world, name, Effect.new(name, function(s)
    return block(s, state)
  end))
end

local function assert_count(actual, expected, label)
  assert(actual == expected,
    string.format("expected %d %s but saw %d", expected, label, actual))
end

local function set_state(world, value)
  require_state(world):set(value)
end

-- Builds the registry of project step handlers.
function M.registry()
  local registry = runtime.registry(new_world, dispose_world)

  registry:step("^a spoke tree$", function(world)
    world.tree = SpokeTree.spawn(LambdaEpoch.new(function(s)
      world.dock = s:call(Dock.new())
      return nil
    end))
  end)

  registry:step("^a state named <([%w_]+)> holding <([%w_]+)>$", function(world, ctx, name_key, value_key)
    world.state = State.new(ctx:value(name_key), ctx:number(value_key))
  end)

  registry:step("^a state holding zero$", function(world)
    world.state = State.new("counter", 0)
  end)

  registry:step("^an effect that observes the state$", function(world)
    attach_state_effect(world, "observer", function(s, state)
      world.effect_runs = world.effect_runs + 1
      world.last_value = s:d(state)
    end)
  end)

  registry:step("^a memo that doubles the state$", function(world)
    attach_state_effect(world, "memo-host", function(s, state)
      world.memo = s:memo(function(m)
        world.memo_computes = world.memo_computes + 1
        return m:d(state) * 2
      end)
    end)
  end)

  registry:step("^an effect that logs mount and cleanup$", function(world)
    attach_state_effect(world, "logger", function(s, state)
      local value = s:d(state)
      world.log[#world.log + 1] = "mount:" .. tostring(value)
      s:on_cleanup(function()
        world.log[#world.log + 1] = "cleanup:" .. tostring(value)
      end)
    end)
  end)

  registry:step("^the state is set to <([%w_]+)>$", function(world, ctx, value_key)
    set_state(world, ctx:number(value_key))
  end)

  registry:step("^the tree is disposed$", function(world)
    dispose_world(world)
  end)

  registry:step("^the effect has run <([%w_]+)> times$", function(world, ctx, runs_key)
    assert_count(world.effect_runs, ctx:number(runs_key), "effect runs")
  end)

  registry:step("^the effect last observed <([%w_]+)>$", function(world, ctx, value_key)
    local expected = ctx:number(value_key)
    assert(world.last_value == expected,
      string.format("expected last observed %s but saw %s", expected, tostring(world.last_value)))
  end)

  registry:step("^the memo value is <([%w_]+)>$", function(world, ctx, value_key)
    assert(world.memo, "no memo has been created yet")
    local expected = ctx:number(value_key)
    local actual = world.memo:now()
    assert(actual == expected,
      string.format("expected memo value %s but saw %s", expected, tostring(actual)))
  end)

  registry:step("^the memo has computed <([%w_]+)> times$", function(world, ctx, count_key)
    assert_count(world.memo_computes, ctx:number(count_key), "memo computations")
  end)

  registry:step("^the effect log is <([%w_]+)>$", function(world, ctx, log_key)
    local expected = ctx:value(log_key)
    local actual = table.concat(world.log, ",")
    assert(actual == expected,
      string.format("expected effect log %q but saw %q", expected, actual))
  end)

  registry:step("^every mount has a matching cleanup$", function(world)
    local mounts, cleanups = 0, 0
    for _, entry in ipairs(world.log) do
      if entry:match("^mount:") then
        mounts = mounts + 1
      elseif entry:match("^cleanup:") then
        cleanups = cleanups + 1
      end
    end
    assert(mounts > 0, "the effect never mounted")
    assert(mounts == cleanups,
      string.format("%d mounts but %d cleanups: %s", mounts, cleanups, table.concat(world.log, ",")))
  end)

  return registry
end

return M
