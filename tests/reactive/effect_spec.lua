local Effect = require("common.packages.spoke.reactive.effect")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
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

  it("wrapper_builder_is_reused_per_effect_and_sealed_between_runs", function()
    local trigger = Trigger.new()
    local state = State.new(1)
    local builders_a = {}
    local builders_b = {}
    local runs_b = 0
    local cleanup_can_mutate

    local tree_a = SpokeTree.spawn(Effect.new(function(s)
      builders_a[#builders_a + 1] = s
      local _ = s:d(state)
      s:on_cleanup(function()
        cleanup_can_mutate = pcall(s.use, s, function() end)
      end)
    end, trigger))
    local tree_b = SpokeTree.spawn(Effect.new(function(s)
      builders_b[#builders_b + 1] = s
      runs_b = runs_b + 1
    end, trigger))

    assert.are.same(#builders_a, 1)
    assert.are.same(#builders_b, 1)
    assert_wrapper_sealed(builders_a[1], state, trigger)

    trigger:invoke()
    trigger:invoke()

    assert.are.same(#builders_a, 3)
    assert.are.same(runs_b, 3)
    assert.is_false(cleanup_can_mutate)
    assert.is_true(rawequal(builders_a[1], builders_a[2]))
    assert.is_true(rawequal(builders_a[2], builders_a[3]))
    assert.is_false(rawequal(builders_a[1], builders_b[1]))
    assert_wrapper_sealed(builders_a[1], state, trigger)

    tree_a:dispose()
    tree_b:dispose()
    assert_wrapper_sealed(builders_a[1], state, trigger)
  end)

  it("signal_effect_reuses_wrapper_and_runs_post_block_attachments", function()
    local selector = State.new(true)
    local a = State.new(1)
    local b = State.new(100)
    local builders = {}
    local disposed_resources = 0
    local derived = Effect.new(function(s)
      builders[#builders + 1] = s
      local _ = s:d(selector)
      s:use(function()
        disposed_resources = disposed_resources + 1
      end)
      s:effect(function(inner)
        inner:on_cleanup(function() end)
      end)
      if selector:now() then
        return a
      end
      return b
    end)
    local tree = SpokeTree.spawn(derived)

    assert.are.same(derived:now(), 1)
    a:set(2)
    assert.are.same(derived:now(), 2)

    selector:set(false)
    assert.are.same(derived:now(), 100)
    b:set(200)
    assert.are.same(derived:now(), 200)
    a:set(3)
    assert.are.same(derived:now(), 200)

    assert.are.same(#builders, 2)
    assert.is_true(rawequal(builders[1], builders[2]))
    assert.are.same(disposed_resources, 1)
    assert_wrapper_sealed(builders[2], a, selector)
    tree:dispose()
    assert.are.same(disposed_resources, 2)
  end)

  it("block_error_seals_wrapper_and_cleans_dropped_dynamic_dependency", function()
    local trigger = Trigger.new()
    local src = State.new(0)
    local extra = State.new(0)
    local should_fail = false
    local captured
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
      captured = s
      local _ = s:d(src)
      if should_fail then
        error("effect-block-boom")
      end
      local _ = s:d(extra)
    end, trigger)
    local tree = SpokeTree.spawn_manual(eff)
    tree:flush()
    assert.are.same(disposed_extra, 0)
    assert_wrapper_sealed(captured, src, trigger)

    tree._log_error = function() end
    should_fail = true
    trigger:invoke()
    tree:flush()

    assert.is_not_nil(eff.fault)
    assert.is_truthy(tostring(eff.fault.cause):find("effect-block-boom", 1, true))
    assert.is_not_nil(tree.fault)
    assert.are.same(disposed_extra, 1)
    assert_wrapper_sealed(captured, src, trigger)
    tree:dispose()
  end)

end)
