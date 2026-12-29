local Effect = require("common.packages.spoke.reactive.effect")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")
local Epoch = require("common.packages.spoke.runtime.epoch")
local EpochFrame = require("common.packages.spoke.runtime.epoch_frame")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")
local BuilderSealing = require("tests.support.builder_sealing")

local assert_sealed = BuilderSealing.assert_sealed

describe("Effect", function()

  it("runs_on_mount", function()
    local runs = 0

    local tree = SpokeTree.spawn(Effect.new("test", function()
      runs = runs + 1
    end))

    assert.are.same(runs, 1)
    tree:dispose()
  end)

  it("reruns_when_dynamic_dependency_changes", function()
    local state = State.new(0)
    local runs = 0
    local last_seen = -1

    local tree = SpokeTree.spawn(Effect.new("test", function(s)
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

    local tree = SpokeTree.spawn(Effect.new("test", function(s)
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

    local tree = SpokeTree.spawn(Effect.new("t", function()
      runs = runs + 1
    end, trigger))

    assert.are.same(runs, 1)

    trigger:invoke()
    assert.are.same(runs, 2)

    trigger:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("dynamic_dependencies_dropped_trigger_no_longer_reruns", function()
    local gate = State.new(true)
    local extra = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(Effect.new("dyn", function(s)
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

  it("rerun_detaches_prior_children", function()
    local state = State.new(0)
    local child_cleanups = 0

    local tree = SpokeTree.spawn(Effect.new("parent", function(s)
      local _ = s:d(state)
      s:effect(function(s2)
        s2:on_cleanup(function()
          child_cleanups = child_cleanups + 1
        end)
      end)
    end))

    assert.are.same(child_cleanups, 0)

    state:set(1)
    assert.are.same(child_cleanups, 1)

    state:set(2)
    assert.are.same(child_cleanups, 2)

    tree:dispose()
  end)

  it("nested_effects_run_in_imperative_order", function()
    local state = State.new(0)
    local log = {}

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      s:effect(function(s2)
        log[#log + 1] = "O1:" .. s2:d(state)
        s2:on_cleanup(function()
          log[#log + 1] = "O1clean"
        end)
        s2:effect(function(s3)
          log[#log + 1] = "I1:" .. s3:d(state)
          s3:on_cleanup(function()
            log[#log + 1] = "I1clean"
          end)
        end)
      end)
      s:effect(function(s2)
        log[#log + 1] = "O2:" .. s2:d(state)
        s2:on_cleanup(function()
          log[#log + 1] = "O2clean"
        end)
        s2:effect(function(s3)
          log[#log + 1] = "I2:" .. s3:d(state)
          s3:on_cleanup(function()
            log[#log + 1] = "I2clean"
          end)
        end)
      end)
    end))

    assert.are.same(log, { "O1:0", "I1:0", "O2:0", "I2:0" })

    log = {}
    state:set(1)
    assert.are.same(log,
      { "I1clean", "O1clean", "O1:1", "I1:1", "I2clean", "O2clean", "O2:1", "I2:1" })

    tree:dispose()
  end)

  it("deferred_execution_child_runs_after_attaching_block", function()
    local log = {}

    local tree = SpokeTree.spawn(Effect.new("outer", function(s)
      log[#log + 1] = "outer:start"
      s:effect(function()
        log[#log + 1] = "inner"
      end)
      log[#log + 1] = "outer:end"
    end))

    assert.are.same(log, { "outer:start", "outer:end", "inner" })
    tree:dispose()
  end)

  it("signal_effect_mirrors_returned_signal", function()
    local source = State.new(10)
    local observed = {}
    local derived

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      derived = s:effect(function()
        return source
      end)
      s:effect(function(s2)
        observed[#observed + 1] = s2:d(derived)
      end)
    end))

    assert.are.same(observed, { 10 })
    assert.are.same(derived:now(), 10)

    source:set(20)
    assert.are.same(observed, { 10, 20 })
    assert.are.same(derived:now(), 20)

    tree:dispose()
  end)

  it("signal_effect_can_attach_nested_children_before_returning_signal", function()
    local input = State.new(1)
    local observed = {}
    local derived

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      derived = s:effect(function(s2)
        local doubled = State.new(s2:d(input) * 2)
        s2:effect(function(s3)
          local v = s3:d(input)
          doubled:set(v * 2)
        end)
        local plus_one = State.new(doubled:now() + 1)
        s2:effect(function(s3)
          local v = s3:d(doubled)
          plus_one:set(v + 1)
        end)
        return plus_one
      end)
      s:effect(function(s2)
        observed[#observed + 1] = s2:d(derived)
      end)
    end))

    assert.are.same(observed, { 3 }) -- 1 * 2 + 1

    input:set(5)
    assert.are.same(observed, { 3, 11 }) -- 5 * 2 + 1

    tree:dispose()
  end)

  it("signal_effect_resets_to_nil_when_rerun_returns_no_signal", function()
    local gate = State.new(true)
    local source = State.new(7)
    local observed = {}
    local derived

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      derived = s:effect(function(s2)
        if s2:d(gate) then
          return source
        end
      end)
      s:effect(function(s2)
        observed[#observed + 1] = s2:d(derived)
      end)
    end))

    assert.are.same(observed, { 7 })
    assert.are.same(derived:now(), 7)

    gate:set(false)
    assert.are.same(observed, { 7, nil })
    assert.is_nil(derived:now())

    source:set(99)
    assert.are.same(observed, { 7, nil })

    tree:dispose()
  end)

  it("signal_effect_cleans_up_old_returned_signal_subscription_on_rerun", function()
    local selector = State.new(true)
    local a = State.new(1)
    local b = State.new(100)
    local observed = {}
    local derived

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      derived = s:effect(function(s2)
        return s2:d(selector) and a or b
      end)
      s:effect(function(s2)
        observed[#observed + 1] = s2:d(derived)
      end)
    end))

    assert.are.same(observed, { 1 })

    selector:set(false)
    assert.are.same(observed, { 1, 100 })

    a:set(2)
    assert.are.same(observed, { 1, 100 })

    b:set(200)
    assert.are.same(observed, { 1, 100, 200 })

    tree:dispose()
  end)

  it("rescheduled_by_later_sibling_reruns_before_other_pending", function()
    local log = {}
    local x = State.new(0)
    local triggered = false

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      s:effect(function(s2)
        log[#log + 1] = "E1:" .. s2:d(x)
      end)
      s:effect(function(s2)
        log[#log + 1] = "E2"
        if not triggered then
          triggered = true
          x:set(1)
        end
      end)
      s:effect(function(s2)
        log[#log + 1] = "E3:" .. s2:d(x)
      end)
    end))

    assert.are.same(log, { "E1:0", "E2", "E1:1", "E3:1" })
    tree:dispose()
  end)

  it("self_reschedules_when_it_writes_a_state_it_reads", function()
    local x = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(Effect.new("inc", function(s)
      runs = runs + 1
      local v = s:d(x)
      if v < 5 then
        x:set(v + 1)
      end
    end))

    assert.are.same(x:now(), 5)
    assert.are.same(runs, 6)
    tree:dispose()
  end)

  it("captured_builder_outside_mutation_window_throws", function()
    local captured

    local tree = SpokeTree.spawn(Effect.new("e", function(s)
      captured = s
    end))

    assert.has_error(function()
      captured:on_cleanup(function() end)
    end)

    tree:dispose()
  end)

  it("stale_dependency_fired_mid_rerun_is_suppressed", function()
    local a = State.new(0)
    local b = State.new(-1)
    local runs = 0

    local tree = SpokeTree.spawn(Effect.new("stale", function(s)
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

  it("reads_same_signal_twice_reruns_once", function()
    local a = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(Effect.new("twice", function(s)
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

  it("dependency_read_order_flips_both_stay_live", function()
    local flip = State.new(false)
    local a = State.new(0)
    local b = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(Effect.new("order", function(s)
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

  it("signal_effect_block_returns_null_exposes_default", function()
    local observed = -1

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      local derived = s:effect(function()
        return nil
      end)
      s:effect(function(s2)
        observed = s2:d(derived)
      end)
    end))

    assert.is_nil(observed)
    tree:dispose()
  end)

  it("signal_effect_block_returns_null_after_value_resets_to_default", function()
    local has_value = State.new(true)
    local source = State.new(7)
    local observed = -1

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      local derived = s:effect(function(s2)
        if s2:d(has_value) then
          return source
        end
      end)
      s:effect(function(s2)
        observed = s2:d(derived)
      end)
    end))

    assert.are.same(observed, 7)

    has_value:set(false)
    assert.is_nil(observed)

    tree:dispose()
  end)

  it("signal_effect_composes_nested_memo_and_handles_repeated_nil_reruns", function()
    local mode = State.new(1)
    local base = State.new(3)
    local observed = {}

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      local derived = s:effect(function(s2)
        local current_mode = s2:d(mode)
        if current_mode == 1 then
          return s2:memo(function(m)
            return m:d(base) * 2 + 1
          end)
        end
        return nil
      end)
      s:effect(function(s2)
        local val = s2:d(derived)
        observed[#observed + 1] = val == nil and "NIL" or val
      end)
    end))

    assert.are.same({ 7 }, observed)

    base:set(5)
    assert.are.same({ 7, 11 }, observed)

    mode:set(2)
    assert.are.same({ 7, 11, "NIL" }, observed)

    mode:set(3)
    assert.are.same({ 7, 11, "NIL" }, observed)

    mode:set(1)
    assert.are.same({ 7, 11, "NIL", 11 }, observed)

    tree:dispose()
  end)

-- Regression for #25: is_signal must stay module-local, not leak onto _G.
-- The eggy host shares one global env across scripts; a leaked helper could
-- be overwritten by (or mislead autocomplete for) unrelated scripts.
  it("is_signal_helper_not_leaked_to_global", function()
    assert.is_nil(rawget(_G, "is_signal"))
  end)

-- #28: signal-returning effects still mirror the signal's current value
-- through now() (regression for the deferred-initializer skip on the
-- non-signal path).
  it("signal_effect_now_tracks_signal_value", function()
    local source = State.new(5)
    local effect

    local tree = SpokeTree.spawn(Effect.new("root", function(s)
      effect = s:effect(function()
        return source
      end)
    end))

    assert.are.same(effect:now(), 5)

    source:set(9)
    assert.are.same(effect:now(), 9)

    tree:dispose()
  end)

-- #42: upstream Effect tolerates a null block as a no-op; a nil-block
-- effect must construct and run without error.
  it("nil_block_effect_is_a_noop", function()
    local tree = SpokeTree.spawn(Effect.new("nil-block", nil))
    assert.is_nil(tree.fault)
    tree:dispose()
  end)

  it("direct_constructor_supports_variadic_triggers", function()
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Effect.new("multi", function()
      runs = runs + 1
    end, t1, t2))

    assert.are.same(runs, 1)

    t1:invoke()
    assert.are.same(runs, 2)

    t2:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("nil_block_preserves_trailing_triggers_without_truncation", function()
    local t1 = Trigger.new()
    local eff = Effect.new("nil-with-trigger", nil, t1)
    assert.are.same(#eff._triggers, 1)
    assert.are.equal(eff._triggers[1], t1)
  end)

  it("tick_builder_from_run_1_is_sealed_during_run_2_without_mutations", function()
    local trigger = Trigger.new()
    local state = State.new(1)
    local builders = {}
    local observed = {}
    local effect
    effect = Effect.new(function(s)
      builders[#builders + 1] = s
      local _ = s:d(state)
      if #builders == 2 then
        local first = builders[1]
        local probe_state = State.new(5)
        local probe_trigger = Trigger.new()
        local child = Epoch.new("late-effect-child")
        local attachments_before = #effect._attachments
        assert_sealed(function() first:d(probe_state) end)
        assert_sealed(function() first:on_cleanup(function() end) end)
        assert_sealed(function() first:subscribe(probe_trigger, function() end) end)
        assert_sealed(function() first:call(child) end)
        assert_sealed(function() first:use(function() end) end)
        assert_sealed(function() first:export("late", 1) end)
        assert_sealed(function() first:import("missing") end)
        assert_sealed(function() first:log("late log") end)
        assert_sealed(function() first:memo(function() return 1 end) end)
        assert_sealed(function() first:effect(function() end) end)
        assert_sealed(function() first:dock("late-dock") end)
        observed.no_dynamic_subscription = #probe_state._trigger._subs == 0
        observed.no_trigger_subscription = #probe_trigger._subs == 0
        observed.child_unattached = child._attached == false
        observed.attachments_unchanged = #effect._attachments == attachments_before
      end
    end, trigger)
    local tree = SpokeTree.spawn(effect)
    assert.are.same(#builders, 1)
    assert_sealed(function() builders[1]:on_cleanup(function() end) end)
    trigger:invoke()
    assert.are.same(#builders, 2)
    assert.is_true(observed.no_dynamic_subscription)
    assert.is_true(observed.no_trigger_subscription)
    assert.is_true(observed.child_unattached)
    assert.is_true(observed.attachments_unchanged)
    assert_sealed(function() builders[2]:on_cleanup(function() end) end)
    assert_sealed(function() builders[1]:use(function() end) end)
    tree:dispose()
  end)

  it("tick_builder_is_sealed_after_block_error", function()
    local trigger = Trigger.new()
    local state = State.new(0)
    local should_fail = false
    local builders = {}
    local effect
    effect = Effect.new(function(s)
      builders[#builders + 1] = s
      local _ = s:d(state)
      if should_fail then
        error("effect-block-boom")
      end
    end, trigger)
    local tree = SpokeTree.spawn_manual(effect)
    tree:flush()
    assert.are.same(#builders, 1)
    assert_sealed(function() builders[1]:d(state) end)
    tree._log_error = function() end
    local probe_state = State.new(9)
    local probe_trigger = Trigger.new()
    local attachments_before = #effect._attachments
    should_fail = true
    trigger:invoke()
    tree:flush()
    assert.is_not_nil(effect.fault)
    assert.is_truthy(tostring(effect.fault.cause):find("effect-block-boom", 1, true))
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
    assert.are.same(#effect._attachments, attachments_before)
    assert_sealed(function() builders[1]:on_cleanup(function() end) end)
    tree:dispose()
  end)

  it("block_error_unsubscribes_dynamic_dependency_dropped_by_failing_run", function()
    local trigger = Trigger.new()
    local src = State.new(0)
    local extra = State.new(0)
    local should_fail = false
    local runs = 0
    local disposed_extra = 0
    local real_subscribe = extra.subscribe
    extra.subscribe = function(self, fn)
      local handle = real_subscribe(self, fn)
      local real_dispose = handle.dispose
      return {
        dispose = function()
          disposed_extra = disposed_extra + 1
          real_dispose(handle)
        end,
      }
    end

    local eff = Effect.new(function(s)
      runs = runs + 1
      local _ = s:d(src)
      if should_fail then
        error("effect-block-boom")
      end
      local _ = s:d(extra)
    end, trigger)
    local tree = SpokeTree.spawn_manual(eff)
    tree:flush()
    assert.are.same(runs, 1)
    assert.are.same(disposed_extra, 0)

    tree._log_error = function() end
    should_fail = true
    trigger:invoke()
    tree:flush()

    assert.are.same(runs, 2)
    assert.is_not_nil(eff.fault)
    assert.is_truthy(tostring(eff.fault.cause):find("effect-block-boom", 1, true))
    assert.are.same(disposed_extra, 1)
    tree:dispose()
  end)

  it("nested_tick_window_keeps_outer_effect_builder_blocked_then_restores_it", function()
    local trigger = Trigger.new()
    local effect
    local outer_builder
    local inner_builder
    local observed = {}
    local cleanup_registered = false
    effect = Effect.new(function(s)
      if outer_builder ~= nil then
        return
      end
      outer_builder = s
      local ok = EpochFrame.run(effect, "Tick", function(inner_tick)
        inner_builder = inner_tick
        observed.outer_blocked_inner = pcall(function() s:on_cleanup(function() end) end)
        observed.d_blocked_inner = pcall(function() s:d(State.new(0)) end)
      end)
      assert.is_true(ok)
      observed.outer_blocked_before_pop = pcall(function() s:export("between", 1) end)
      SpokeRuntime.pop()
      observed.outer_restored_after_pop = pcall(function()
        s:on_cleanup(function() cleanup_registered = true end)
      end)
    end, trigger)
    local tree = SpokeTree.spawn(effect)
    assert.is_not_nil(outer_builder)
    assert.is_not_nil(inner_builder)
    assert.is_false(observed.outer_blocked_inner)
    assert.is_false(observed.d_blocked_inner)
    assert.is_false(observed.outer_blocked_before_pop)
    assert.is_true(observed.outer_restored_after_pop)
    assert_sealed(function() outer_builder:on_cleanup(function() end) end)
    assert_sealed(function() inner_builder:on_cleanup(function() end) end)
    tree:dispose()
    assert.is_true(cleanup_registered)
  end)

end)
