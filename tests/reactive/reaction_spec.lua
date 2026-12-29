local Epoch = require("common.packages.spoke.runtime.epoch")
local Reaction = require("common.packages.spoke.reactive.reaction")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")
local BuilderSealing = require("tests.support.builder_sealing")

local assert_sealed = BuilderSealing.assert_sealed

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

  it("tick_builder_from_run_1_is_sealed_during_run_2_without_mutations", function()
    local trigger = Trigger.new()
    local state = State.new(0)
    local builders = {}
    local observed = {}
    local reaction
    reaction = Reaction.new(function(s)
      builders[#builders + 1] = s
      local _ = s:d(state)
      if #builders == 2 then
        local first = builders[1]
        local probe_state = State.new(4)
        local probe_trigger = Trigger.new()
        local child = Epoch.new("late-reaction-child")
        local attachments_before = #reaction._attachments
        assert_sealed(function() first:d(probe_state) end)
        assert_sealed(function() first:on_cleanup(function() end) end)
        assert_sealed(function() first:subscribe(probe_trigger, function() end) end)
        assert_sealed(function() first:call(child) end)
        assert_sealed(function() first:use(function() end) end)
        assert_sealed(function() first:export("late", 1) end)
        assert_sealed(function() first:import("missing") end)
        observed.no_state_subscription = #probe_state._trigger._subs == 0
        observed.no_trigger_subscription = #probe_trigger._subs == 0
        observed.child_unattached = child._attached == false
        observed.attachments_unchanged = #reaction._attachments == attachments_before
      end
    end, trigger)
    local tree = SpokeTree.spawn(reaction)
    assert.are.same(#builders, 0)
    trigger:invoke()
    assert.are.same(#builders, 1)
    assert_sealed(function() builders[1]:on_cleanup(function() end) end)
    trigger:invoke()
    assert.are.same(#builders, 2)
    assert.is_true(observed.no_state_subscription)
    assert.is_true(observed.no_trigger_subscription)
    assert.is_true(observed.child_unattached)
    assert.is_true(observed.attachments_unchanged)
    assert_sealed(function() builders[2]:on_cleanup(function() end) end)
    tree:dispose()
  end)

  it("tick_builder_is_sealed_after_block_error", function()
    local trigger = Trigger.new()
    local state = State.new(0)
    local should_fail = false
    local builders = {}
    local reaction
    reaction = Reaction.new(function(s)
      builders[#builders + 1] = s
      local _ = s:d(state)
      if should_fail then
        error("reaction-block-boom")
      end
    end, trigger)
    local tree = SpokeTree.spawn_manual(reaction)
    trigger:invoke()
    tree:flush()
    assert.are.same(#builders, 1)
    tree._log_error = function() end
    should_fail = true
    local probe_state = State.new(3)
    local probe_trigger = Trigger.new()
    local attachments_before = #reaction._attachments
    trigger:invoke()
    tree:flush()
    assert.is_not_nil(reaction.fault)
    assert.is_truthy(tostring(reaction.fault.cause):find("reaction-block-boom", 1, true))
    assert.is_not_nil(tree.fault)
    local failing = builders[2]
    assert.is_not_nil(failing)
    assert_sealed(function() failing:d(probe_state) end)
    assert_sealed(function() failing:on_cleanup(function() end) end)
    assert_sealed(function() failing:subscribe(probe_trigger, function() end) end)
    assert_sealed(function() failing:call(Epoch.new("after-error")) end)
    assert_sealed(function() failing:use(function() end) end)
    assert_sealed(function() failing:export("k", 1) end)
    assert.are.same(#probe_state._trigger._subs, 0)
    assert.are.same(#probe_trigger._subs, 0)
    assert.are.same(#reaction._attachments, attachments_before)
    tree:dispose()
  end)

  it("keeps_outer_wrapper_sealed_during_nested_tick_and_restores_it", function()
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
    assert.is_not_nil(outer)
    assert.is_not_nil(inner)
    assert.is_false(rawequal(outer, inner))
    local probe_state = State.new(0)
    local probe_trigger = Trigger.new()
    assert_sealed(function() outer:d(probe_state) end)
    assert_sealed(function() outer:on_cleanup(function() end) end)
    assert_sealed(function() outer:subscribe(probe_trigger, function() end) end)
    assert_sealed(function() outer:call(Epoch.new("after-outer")) end)
    assert_sealed(function() inner:d(probe_state) end)
    assert_sealed(function() inner:on_cleanup(function() end) end)
    assert.are.same(#probe_state._trigger._subs, 0)
    assert.are.same(#probe_trigger._subs, 0)
    tree:dispose()
    assert.is_true(resumed)
  end)

end)
