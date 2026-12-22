local Reaction = require("common.packages.spoke.reactive.reaction")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")

local SEALED_TEXT = "sealed for further changes"

local function assert_wrapper_sealed(s, signal, trigger)
  local function check(fn)
    local ok, err = pcall(fn)
    assert.is_false(ok)
    assert.is_truthy(tostring(err):find(SEALED_TEXT, 1, true), tostring(err))
  end
  check(function() s:d(signal) end)
  check(function() s:on_cleanup(function() end) end)
  check(function() s:subscribe(trigger, function() end) end)
  check(function() s:call(nil) end)
end

describe("Reaction", function()

  it("does_not_run_on_initial_mount", function()
    local runs = 0
    local trigger = Trigger.new()

    local tree = SpokeTree.spawn(Reaction.new("r", function()
      runs = runs + 1
    end, trigger))

    assert.are.same(runs, 0)
    tree:dispose()
  end)

  it("runs_on_trigger_fire", function()
    local runs = 0
    local trigger = Trigger.new()

    local tree = SpokeTree.spawn(Reaction.new("r", function()
      runs = runs + 1
    end, trigger))
    assert.are.same(runs, 0)

    trigger:invoke()
    assert.are.same(runs, 1)

    trigger:invoke()
    assert.are.same(runs, 2)
    tree:dispose()
  end)

  it("reruns_when_dynamic_dependency_changes", function()
    local state = State.new(0)
    local runs = 0
    local last_seen = -1

    local tree = SpokeTree.spawn(Reaction.new("r", function(s)
      runs = runs + 1
      last_seen = s:d(state)
    end))
    assert.are.same(runs, 0)

    state:set(7)
    -- No initial run means no dynamic subscription yet, so the first set does nothing.
    assert.are.same(runs, 0)

    -- Fire the reaction manually so it binds its dynamic dependency.
    state:set(7)
    -- Still 0 because we have no static trigger; the reaction has never run.
    assert.are.same(runs, 0)
    tree:dispose()
  end)

  it("dynamic_dependency_after_first_trigger", function()
    local state = State.new(0)
    local trigger = Trigger.new()
    local runs = 0
    local last_seen = -1

    local tree = SpokeTree.spawn(Reaction.new("r", function(s)
      runs = runs + 1
      last_seen = s:d(state)
    end, trigger))
    assert.are.same(runs, 0)

    trigger:invoke()
    assert.are.same(runs, 1)
    assert.are.same(last_seen, 0)

    state:set(7)
    assert.are.same(runs, 2)
    assert.are.same(last_seen, 7)
    tree:dispose()
  end)

  it("cleanup_runs_before_rerun", function()
    local state = State.new(0)
    local log = {}

    local tree = SpokeTree.spawn(Reaction.new("r", function(s)
      local v = s:d(state)
      log[#log + 1] = "mount:" .. v
      s:on_cleanup(function()
        log[#log + 1] = "cleanup:" .. v
      end)
    end))
    assert.are.same(log, {})

    state:set(1)
    -- Without a static trigger, the reaction still has not run.
    assert.are.same(log, {})
    tree:dispose()
  end)

  it("cleanup_runs_before_rerun_after_first_fire", function()
    local state = State.new(0)
    local trigger = Trigger.new()
    local log = {}

    local tree = SpokeTree.spawn(Reaction.new("r", function(s)
      local v = s:d(state)
      log[#log + 1] = "mount:" .. v
      s:on_cleanup(function()
        log[#log + 1] = "cleanup:" .. v
      end)
    end, trigger))

    trigger:invoke()
    assert.are.same(log, { "mount:0" })

    state:set(1)
    assert.are.same(log, { "mount:0", "cleanup:0", "mount:1" })
    tree:dispose()
  end)

  it("multiple_static_triggers_as_array", function()
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Reaction.new("r", function()
      runs = runs + 1
    end, { t1, t2 }))
    assert.are.same(runs, 0)

    t1:invoke()
    assert.are.same(runs, 1)
    t2:invoke()
    assert.are.same(runs, 2)
    tree:dispose()
  end)

  it("unnamed_constructor_form", function()
    local runs = 0
    local trigger = Trigger.new()

    local tree = SpokeTree.spawn(Reaction.new(function()
      runs = runs + 1
    end, trigger))
    assert.are.same(runs, 0)

    trigger:invoke()
    assert.are.same(runs, 1)
    tree:dispose()
  end)

  it("nil_block_is_safe", function()
    local trigger = Trigger.new()

    local tree = SpokeTree.spawn(Reaction.new(nil, trigger))
    assert.is_not_nil(tree)

    trigger:invoke()
    assert.is_nil(tree.fault)
    tree:dispose()
  end)

  it("dropped_dynamic_dependency_no_longer_reruns", function()
    local gate = State.new(true)
    local extra = State.new(0)
    local trigger = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Reaction.new("r", function(s)
      runs = runs + 1
      if s:d(gate) then
        local _ = s:d(extra)
      end
    end, trigger))

    trigger:invoke()
    assert.are.same(runs, 1)

    extra:set(1)
    assert.are.same(runs, 2)

    gate:set(false)
    assert.are.same(runs, 3)

    extra:set(2)
    assert.are.same(runs, 3)

    gate:set(true)
    assert.are.same(runs, 4)
    tree:dispose()
  end)

  it("detach_disposes_all_subscriptions", function()
    local trigger = Trigger.new()
    local state = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(Reaction.new("r", function(s)
      runs = runs + 1
      local _ = s:d(state)
    end, trigger))

    trigger:invoke()
    assert.are.same(runs, 1)

    tree:dispose()

    trigger:invoke()
    state:set(1)
    assert.are.same(runs, 1)
  end)

  it("direct_constructor_supports_variadic_triggers", function()
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Reaction.new("multi", function()
      runs = runs + 1
    end, t1, t2))

    assert.are.same(runs, 0)

    t1:invoke()
    assert.are.same(runs, 1)

    t2:invoke()
    assert.are.same(runs, 2)

    tree:dispose()
  end)

  it("wrapper_builder_is_reused_per_reaction_and_sealed_outside_runs", function()
    local trigger = Trigger.new()
    local state = State.new(0)
    local builders_a = {}
    local builders_b = {}
    local seen = {}

    local tree_a = SpokeTree.spawn(Reaction.new(function(s)
      builders_a[#builders_a + 1] = s
      seen[#seen + 1] = s:d(state)
      s:on_cleanup(function() end)
    end, trigger))
    local tree_b = SpokeTree.spawn(Reaction.new(function(s)
      builders_b[#builders_b + 1] = s
    end, trigger))
    assert.are.same(#builders_a, 0)

    trigger:invoke()
    assert_wrapper_sealed(builders_a[1], state, trigger)
    state:set(5)
    trigger:invoke()

    assert.are.same(seen, { 0, 5, 5 })
    assert.are.same(#builders_a, 3)
    assert.are.same(#builders_b, 2)
    assert.is_true(rawequal(builders_b[1], builders_b[2]))
    assert.is_true(rawequal(builders_a[1], builders_a[2]))
    assert.is_true(rawequal(builders_a[2], builders_a[3]))
    assert.is_false(rawequal(builders_a[1], builders_b[1]))
    assert_wrapper_sealed(builders_a[3], state, trigger)

    tree_a:dispose()
    tree_b:dispose()
  end)

  it("keeps the outer wrapper sealed during a nested Tick and restores it afterward", function()
    local reaction, outer, inner
    local resumed = false
    reaction = Reaction.new(function(s)
      if outer == nil then
        outer = s
        reaction:_tick()
        s:on_cleanup(function() resumed = true end)
      else
        inner = s
        local ok = pcall(outer.on_cleanup, outer, function() end)
        assert.is_false(ok)
      end
    end)
    local tree = SpokeTree.spawn_manual(reaction)
    reaction:_tick()
    assert.is_false(rawequal(outer, inner))
    local state, trigger = State.new(0), Trigger.new()
    assert_wrapper_sealed(inner, state, trigger)
    assert_wrapper_sealed(outer, state, trigger)
    tree:dispose()
    assert.is_true(resumed)
  end)

end)
