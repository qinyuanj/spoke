local Computation = require("common.packages.spoke.reactive.computation")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")

local DependencyTracker = Computation.DependencyTracker

-- Minimal Computation subclass standing in for Effect (ported later), the same
-- way upstream tests exercise the base through Effect.
local TestEffect = Computation.extend("TestEffect", {
  constructor = function(self, block, triggers)
    Computation.constructor(self, triggers)
    self._block = block
  end,

  on_run = function(self, s)
    self._block(EffectBuilder.new(function(signal)
      self:_add_dynamic_trigger(signal)
    end, s))
  end,
})

describe("Computation", function()

  it("runs_once_on_mount", function()
    local runs = 0
    local tree = SpokeTree.spawn(TestEffect.new("test", function()
      runs = runs + 1
    end))

    assert.are.same(runs, 1)
    tree:dispose()
  end)

  it("reruns_when_dynamic_dependency_changes", function()
    local state = State.new(0)
    local runs = 0
    local last_seen = -1

    local tree = SpokeTree.spawn(TestEffect.new("test", function(s)
      runs = runs + 1
      last_seen = s:d(state)
    end))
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

    local tree = SpokeTree.spawn(TestEffect.new("test", function(s)
      local v = s:d(state)
      log[#log + 1] = "mount:" .. v
      s:on_cleanup(function()
        log[#log + 1] = "cleanup:" .. v
      end)
    end))

    state:set(1)

    assert.are.same(log, { "mount:0", "cleanup:0", "mount:1" })
    tree:dispose()
  end)

  it("static_trigger_reruns_on_fire", function()
    local trigger = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("t", function()
      runs = runs + 1
    end, trigger))
    assert.are.same(runs, 1)

    trigger:invoke()
    assert.are.same(runs, 2)

    trigger:invoke()
    assert.are.same(runs, 3)
    tree:dispose()
  end)

  it("multiple_static_triggers_as_array", function()
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("t", function()
      runs = runs + 1
    end, { t1, t2 }))

    t1:invoke()
    t2:invoke()

    assert.are.same(runs, 3)
    tree:dispose()
  end)

  it("dropped_dynamic_dependency_no_longer_reruns", function()
    local gate = State.new(true)
    local extra = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("dyn", function(s)
      runs = runs + 1
      if s:d(gate) then
        local _ = s:d(extra)
      end
    end))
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

  it("stale_dependency_fired_mid_rerun_is_suppressed", function()
    -- The block writes b before reading it, so at the instant of the write the
    -- computation is not yet subscribed to b this run; the write cannot schedule
    -- a redundant rerun.
    local a = State.new(0)
    local b = State.new(-1)
    local runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("stale", function(s)
      local av = s:d(a)
      b:set(av)
      local _ = s:d(b)
      runs = runs + 1
    end))
    assert.are.same(runs, 1)

    a:set(5)
    assert.are.same(runs, 2)
    tree:dispose()
  end)

  it("reading_same_signal_twice_reruns_once_per_change", function()
    local a = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("twice", function(s)
      local _ = s:d(a)
      local _ = s:d(a)
      runs = runs + 1
    end))
    assert.are.same(runs, 1)

    a:set(1)
    assert.are.same(runs, 2)

    a:set(2)
    assert.are.same(runs, 3)
    tree:dispose()
  end)

  it("read_order_flip_keeps_both_dependencies_live", function()
    local flip = State.new(false)
    local a = State.new(0)
    local b = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("order", function(s)
      runs = runs + 1
      if s:d(flip) then
        local _ = s:d(a)
        local _ = s:d(b)
      else
        local _ = s:d(b)
        local _ = s:d(a)
      end
    end))
    assert.are.same(runs, 1)

    flip:set(true)
    assert.are.same(runs, 2)

    a:set(1)
    assert.are.same(runs, 3)

    b:set(1)
    assert.are.same(runs, 4)
    tree:dispose()
  end)

  it("block_error_faults_epoch_and_dynamic_tracking_still_ends", function()
    local a = State.new(0)
    local b = State.new(0)
    local should_raise = false
    local runs = 0
    local comp = TestEffect.new("raising", function(s)
      runs = runs + 1
      local _ = s:d(a)
      if should_raise then
        error("boom")
      end
      local _ = s:d(b)
    end)

    local previous_log = SpokeError.log
    SpokeError.log = function() end
    local tree = SpokeTree.spawn(comp)
    should_raise = true
    a:set(1)
    SpokeError.log = previous_log

    assert.is_not_nil(comp.fault)
    assert.are.same(runs, 2)
    -- The finally-equivalent dropped b before it was read. Its later write
    -- must not schedule another run of this computation.
    b:set(1)
    assert.are.same(runs, 2)
    tree:dispose()
  end)

  it("detach_disposes_all_subscriptions", function()
    local trigger = Trigger.new()
    local state = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("t", function(s)
      runs = runs + 1
      local _ = s:d(state)
    end, trigger))
    assert.are.same(runs, 1)

    tree:dispose()

    trigger:invoke()
    state:set(1)
    assert.are.same(runs, 1)
  end)

end)

describe("DependencyTracker", function()

  it("static_trigger_schedules_until_disposed", function()
    local trigger = Trigger.new()
    local scheduled = 0
    local tracker = DependencyTracker.new(function()
      scheduled = scheduled + 1
    end)

    tracker:add_static(trigger)
    trigger:invoke()
    assert.are.same(scheduled, 1)

    tracker:dispose()
    trigger:invoke()
    assert.are.same(scheduled, 1)
  end)

  it("first_read_at_a_slot_subscribes", function()
    local a = Trigger.new()
    local scheduled = 0
    local tracker = DependencyTracker.new(function()
      scheduled = scheduled + 1
    end)

    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    tracker:end_dynamic()

    a:invoke()
    assert.are.same(scheduled, 1)
  end)

  it("different_signal_at_slot_swaps_subscription", function()
    local a = Trigger.new()
    local b = Trigger.new()
    local scheduled = 0
    local tracker = DependencyTracker.new(function()
      scheduled = scheduled + 1
    end)

    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    tracker:end_dynamic()

    tracker:begin_dynamic()
    tracker:add_dynamic(b)
    tracker:end_dynamic()

    a:invoke()
    assert.are.same(scheduled, 0)

    b:invoke()
    assert.are.same(scheduled, 1)
  end)

  it("slots_beyond_current_run_are_unsubscribed", function()
    local a = Trigger.new()
    local b = Trigger.new()
    local scheduled = 0
    local tracker = DependencyTracker.new(function()
      scheduled = scheduled + 1
    end)

    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    tracker:add_dynamic(b)
    tracker:end_dynamic()

    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    tracker:end_dynamic()

    b:invoke()
    assert.are.same(scheduled, 0)

    a:invoke()
    assert.are.same(scheduled, 1)
  end)

  it("stale_slot_callback_is_suppressed", function()
    local a = Trigger.new()
    local b = Trigger.new()
    local scheduled = 0
    local tracker = DependencyTracker.new(function()
      scheduled = scheduled + 1
    end)

    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    tracker:add_dynamic(b)
    tracker:end_dynamic()

    -- Next run: b fires after its slot was taken by a previous run, but before
    -- the slot is re-established this run. The callback is stale and must not
    -- schedule.
    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    b:invoke()
    assert.are.same(scheduled, 0)

    tracker:add_dynamic(b)
    tracker:end_dynamic()
    b:invoke()
    assert.are.same(scheduled, 1)
  end)

  it("duplicate_reads_take_two_slots_and_both_fire", function()
    -- Two slots, two callbacks: the coalescing into one tick happens at the
    -- epoch level, not in the tracker.
    local a = Trigger.new()
    local scheduled = 0
    local tracker = DependencyTracker.new(function()
      scheduled = scheduled + 1
    end)

    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    tracker:add_dynamic(a)
    tracker:end_dynamic()

    a:invoke()
    assert.are.same(scheduled, 2)
  end)

  it("dispose_drops_dynamic_subscriptions", function()
    local a = Trigger.new()
    local scheduled = 0
    local tracker = DependencyTracker.new(function()
      scheduled = scheduled + 1
    end)

    tracker:begin_dynamic()
    tracker:add_dynamic(a)
    tracker:end_dynamic()

    tracker:dispose()
    a:invoke()
    assert.are.same(scheduled, 0)
  end)

end)
