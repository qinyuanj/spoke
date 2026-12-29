local Epoch = require("common.packages.spoke.runtime.epoch")
local Phase = require("common.packages.spoke.reactive.phase")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")
local BuilderSealing = require("tests.support.builder_sealing")

local assert_sealed = BuilderSealing.assert_sealed

describe("Phase", function()

  it("mounts_and_unmounts_on_bool_flip", function()
    local gate = State.new(false)
    local mounted = 0
    local cleaned = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function(s)
      mounted = mounted + 1
      s:on_cleanup(function()
        cleaned = cleaned + 1
      end)
    end))

    assert.are.same(mounted, 0, "Phase should not mount while gate=false")

    gate:set(true)
    assert.are.same(mounted, 1)
    assert.are.same(cleaned, 0)

    gate:set(false)
    assert.are.same(mounted, 1)
    assert.are.same(cleaned, 1)

    gate:set(true)
    assert.are.same(mounted, 2)
    assert.are.same(cleaned, 1)

    tree:dispose()
  end)

  it("mounts_on_spawn_when_gate_initially_true", function()
    local gate = State.new(true)
    local mounted = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      mounted = mounted + 1
    end))

    assert.are.same(mounted, 1)

    gate:set(false)
    assert.are.same(mounted, 1)

    gate:set(true)
    assert.are.same(mounted, 2)

    tree:dispose()
  end)

  it("reruns_while_mounted_when_additional_triggers_fire", function()
    local gate = State.new(true)
    local pulse = Trigger.new()
    local runs = 0
    local cleanups = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function(s)
      runs = runs + 1
      s:on_cleanup(function()
        cleanups = cleanups + 1
      end)
    end, pulse))

    assert.are.same(runs, 1)
    assert.are.same(cleanups, 0)

    pulse:invoke()
    assert.are.same(runs, 2)
    assert.are.same(cleanups, 1)

    pulse:invoke()
    assert.are.same(runs, 3)
    assert.are.same(cleanups, 2)

    tree:dispose()
  end)

  it("additional_triggers_do_not_mount_when_gate_is_false", function()
    local gate = State.new(false)
    local pulse = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      runs = runs + 1
    end, pulse))

    pulse:invoke()
    assert.are.same(runs, 0, "Triggers should not cause Phase block to run while gate=false")

    gate:set(true)
    assert.are.same(runs, 1)

    tree:dispose()
  end)

  it("dynamic_dependencies_are_removed_while_unmounted", function()
    local gate = State.new(false)
    local extra = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function(s)
      runs = runs + 1
      if s:d(gate) then
        local _ = s:d(extra)
      end
    end))

    assert.are.same(runs, 0)

    gate:set(true)
    assert.are.same(runs, 1)

    extra:set(1)
    assert.are.same(runs, 2)

    gate:set(false)
    assert.are.same(runs, 2)

    extra:set(2)
    assert.are.same(runs, 2)

    gate:set(true)
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("named_and_unnamed_constructors", function()
    local gate = State.new(true)

    local named = Phase.new("named_phase", gate, function() end)
    assert.are.same(named.name, "named_phase")

    local unnamed = Phase.new(gate, function() end)
    assert.are.same(unnamed.name, "Phase")
  end)

  it("explicit_triggers_as_array", function()
    local gate = State.new(true)
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      runs = runs + 1
    end, { t1, t2 }))

    t1:invoke()
    assert.are.same(runs, 2)

    t2:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("explicit_triggers_as_varargs", function()
    local gate = State.new(true)
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      runs = runs + 1
    end, t1, t2))

    t1:invoke()
    assert.are.same(runs, 2)

    t2:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("tick_builder_from_run_1_is_sealed_during_run_2_without_mutations", function()
    local gate = State.new(true)
    local pulse = Trigger.new()
    local src = State.new(10)
    local builders = {}
    local observed = {}
    local phase
    phase = Phase.new(gate, function(s)
      builders[#builders + 1] = s
      local _ = s:d(src)
      if #builders == 2 then
        local first = builders[1]
        local probe_state = State.new(3)
        local probe_trigger = Trigger.new()
        local child = Epoch.new("late-phase-child")
        local attachments_before = #phase._attachments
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
        observed.attachments_unchanged = #phase._attachments == attachments_before
      end
    end, pulse)
    local tree = SpokeTree.spawn(phase)
    assert.are.same(#builders, 1)
    assert_sealed(function() builders[1]:on_cleanup(function() end) end)
    pulse:invoke()
    assert.are.same(#builders, 2)
    assert.is_true(observed.no_state_subscription)
    assert.is_true(observed.no_trigger_subscription)
    assert.is_true(observed.child_unattached)
    assert.is_true(observed.attachments_unchanged)
    assert_sealed(function() builders[2]:on_cleanup(function() end) end)
    tree:dispose()
  end)

  it("tick_builder_is_sealed_after_block_error", function()
    local gate = State.new(true)
    local pulse = Trigger.new()
    local should_fail = false
    local builders = {}
    local phase
    phase = Phase.new(gate, function(s)
      builders[#builders + 1] = s
      if should_fail then
        error("phase-block-boom")
      end
    end, pulse)
    local tree = SpokeTree.spawn_manual(phase)
    tree:flush()
    assert.are.same(#builders, 1)
    tree._log_error = function() end
    should_fail = true
    local probe_state = State.new(0)
    local probe_trigger = Trigger.new()
    local attachments_before = #phase._attachments
    pulse:invoke()
    tree:flush()
    assert.is_not_nil(phase.fault)
    assert.is_truthy(tostring(phase.fault.cause):find("phase-block-boom", 1, true))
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
    assert.are.same(#phase._attachments, attachments_before)
    tree:dispose()
  end)

  it("keeps_outer_wrapper_sealed_during_nested_tick_and_restores_it", function()
    local gate = State.new(true)
    local pulse = Trigger.new()
    local phase, outer, inner
    local resumed = false
    phase = Phase.new(gate, function(s)
      if outer == nil then
        outer = s
        phase:_tick()
        s:on_cleanup(function() resumed = true end)
      else
        inner = s
        local ok = pcall(outer.on_cleanup, outer, function() end)
        assert.is_false(ok)
      end
    end, pulse)
    local tree = SpokeTree.spawn_manual(phase)
    tree:flush()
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
