-- Project step handlers under the acceptance4lua protocol.
--
-- handlers() returns a map from exact IR step text (placeholders included) to
-- function(world, example, step, resolved_text). The acceptance4lua runtime
-- looks handlers up by the step text as written in the feature and resolves
-- <placeholders> from the current example row. Repeated step shapes that vary
-- only by example values share one implementation; the literal "counter"
-- wording is a separate key with the same behavior.

local Dock = require("src.spoke.runtime.dock")
local Effect = require("src.spoke.reactive.effect")
local LambdaEpoch = require("src.spoke.runtime.lambda_epoch")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local State = require("src.spoke.reactive.state")

local M = {}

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

local function number_from(text, pattern, label)
  local value = text:match(pattern)
  assert(value ~= nil, "cannot parse " .. label .. " from: " .. text)
  return tonumber(value)
end

-- os.rename(path, path) is a no-op that reports existence for both files and
-- directories; io.open alone would misreport directories as absent.
local function path_exists(path)
  return os.rename(path, path) ~= nil
end

local function register()
  local state_named_holding = function(world, _, _, resolved_text)
    local name, value = resolved_text:match("^a state named (%S+) holding (%S+)$")
    assert(name ~= nil and value ~= nil, "cannot parse state step from: " .. resolved_text)
    world.state = State.new(name, tonumber(value))
  end

  local state_holding_zero = function(world)
    world.state = State.new("counter", 0)
  end

  local state_is_named = function(world, _, _, resolved_text)
    local expected = resolved_text:match("^the state is named (%S+)$")
    assert(expected ~= nil, "cannot parse state name step from: " .. resolved_text)
    local actual = require_state(world).name
    assert(actual == expected,
      string.format("expected state name %s but saw %s", expected, tostring(actual)))
  end

  local state_initially_holds = function(world, _, _, resolved_text)
    local expected = number_from(
      resolved_text,
      "^the state initially holds (%S+)$",
      "initial state value step"
    )
    local actual = require_state(world):now()
    assert(actual == expected,
      string.format("expected initial state value %s but saw %s", expected, tostring(actual)))
  end

  local observe_state = function(world)
    attach_state_effect(world, "observer", function(s, state)
      world.effect_runs = (world.effect_runs or 0) + 1
      world.last_value = s:d(state)
    end)
  end

  local memo_doubles_state = function(world)
    attach_state_effect(world, "memo-host", function(s, state)
      world.memo = s:memo(function(m)
        world.memo_computes = (world.memo_computes or 0) + 1
        return m:d(state) * 2
      end)
    end)
  end

  local log_mount_cleanup = function(world)
    world.log = world.log or {}
    attach_state_effect(world, "logger", function(s, state)
      local value = s:d(state)
      world.log[#world.log + 1] = "mount:" .. tostring(value)
      s:on_cleanup(function()
        world.log[#world.log + 1] = "cleanup:" .. tostring(value)
      end)
    end)
  end

  local set_state = function(world, _, _, resolved_text)
    local value = number_from(resolved_text, "^the state is set to (%S+)$", "set step")
    require_state(world):set(value)
  end

  local dispose_tree = function(world)
    if world.tree then
      world.tree:dispose()
      world.tree = nil
    end
  end

  local effect_ran_times = function(world, _, _, resolved_text)
    local expected = number_from(resolved_text, "^the effect has run (%S+) times$", "runs step")
    assert_count(world.effect_runs or 0, expected, "effect runs")
  end

  local effect_last_observed = function(world, _, _, resolved_text)
    local expected = number_from(resolved_text, "^the effect last observed (%S+)$", "observed step")
    assert(world.last_value == expected,
      string.format("expected last observed %s but saw %s", expected, tostring(world.last_value)))
  end

  local memo_value_is = function(world, _, _, resolved_text)
    local expected = number_from(resolved_text, "^the memo value is (%S+)$", "memo value step")
    assert(world.memo, "no memo has been created yet")
    local actual = world.memo:now()
    assert(actual == expected,
      string.format("expected memo value %s but saw %s", expected, tostring(actual)))
  end

  local memo_computed_times = function(world, _, _, resolved_text)
    local expected = number_from(resolved_text, "^the memo has computed (%S+) times$", "computes step")
    assert_count(world.memo_computes or 0, expected, "memo computations")
  end

  local effect_log_is = function(world, _, _, resolved_text)
    local expected = resolved_text:match("^the effect log is (%S+)$")
    assert(expected ~= nil, "cannot parse effect log step from: " .. resolved_text)
    local actual = table.concat(world.log or {}, ",")
    assert(actual == expected,
      string.format("expected effect log %q but saw %q", expected, actual))
  end

  local every_mount_has_cleanup = function(world)
    local mounts, cleanups = 0, 0
    for _, entry in ipairs(world.log or {}) do
      if entry:match("^mount:") then
        mounts = mounts + 1
      elseif entry:match("^cleanup:") then
        cleanups = cleanups + 1
      end
    end
    assert(mounts > 0, "the effect never mounted")
    assert(mounts == cleanups,
      string.format("%d mounts but %d cleanups: %s", mounts, cleanups, table.concat(world.log or {}, ",")))
  end

  local repository_is_a_library = function(world)
    world.repository = "library"
  end

  local path_does_not_exist = function(world, _, _, resolved_text)
    local removed = resolved_text:match("^the path (%S+) does not exist$")
    assert(removed ~= nil, "cannot parse path step from: " .. resolved_text)
    assert(not path_exists(removed),
      string.format("expected the path %s to not exist", removed))
  end

  local load_library_facade = function(world)
    world.facade = require("src.spoke")
  end

  local src_spoke_loaded = function(world)
    assert(world.facade ~= nil, "the library facade has not been loaded")
  end

  return {
    ["a spoke tree"] = function(world)
      world.tree = SpokeTree.spawn(LambdaEpoch.new(function(s)
        world.dock = s:call(Dock.new())
        return nil
      end))
    end,
    ["a state named <state_name> holding <initial_value>"] = state_named_holding,
    ["a state named counter holding <initial_value>"] = state_named_holding,
    ["a state holding zero"] = state_holding_zero,
    ["the state is named <expected_state_name>"] = state_is_named,
    ["the state initially holds <expected_initial_value>"] = state_initially_holds,
    ["an effect that observes the state"] = observe_state,
    ["a memo that doubles the state"] = memo_doubles_state,
    ["an effect that logs mount and cleanup"] = log_mount_cleanup,
    ["the state is set to <new_value>"] = set_state,
    ["the tree is disposed"] = dispose_tree,
    ["the effect has run <expected_runs> times"] = effect_ran_times,
    ["the effect last observed <expected_value>"] = effect_last_observed,
    ["the memo value is <expected_memo>"] = memo_value_is,
    ["the memo has computed <expected_computes> times"] = memo_computed_times,
    ["the effect log is <expected_log>"] = effect_log_is,
    ["every mount has a matching cleanup"] = every_mount_has_cleanup,
    ["the repository is distributed as a library"] = repository_is_a_library,
    ["the path <removed_path> does not exist"] = path_does_not_exist,
    ["the library facade is loaded"] = load_library_facade,
    ["src.spoke is loaded"] = src_spoke_loaded,
  }
end

function M.handlers()
  return register()
end

return M
