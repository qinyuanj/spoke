local Computation = require("common.packages.spoke.reactive.computation")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")
local EpochFrame = require("common.packages.spoke.runtime.epoch_frame")
local Memo = require("common.packages.spoke.reactive.memo")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")
local BuilderSealing = require("tests.support.builder_sealing")

local assert_sealed = BuilderSealing.assert_sealed

-- Minimal Computation subclass driving an EffectBuilder, standing in for
-- Effect (ported later).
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

describe("Memo", function()

  it("now_returns_computed_value", function()
    local src = State.new(5)
    local doubled

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      doubled = s:memo(function(m)
        return m:d(src) * 2
      end)
    end))

    assert.are.same(doubled:now(), 10)

    src:set(7)
    assert.are.same(doubled:now(), 14)

    tree:dispose()
  end)

  it("recomputes_on_dependency_change", function()
    local a = State.new(2)
    local b = State.new(3)
    local sum

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      sum = s:memo(function(m)
        return m:d(a) + m:d(b)
      end)
    end))

    assert.are.same(sum:now(), 5)

    a:set(10)
    assert.are.same(sum:now(), 13)

    b:set(20)
    assert.are.same(sum:now(), 30)

    tree:dispose()
  end)

  it("recompute_switches_dynamic_dependencies", function()
    local gate = State.new(true)
    local a = State.new(1)
    local b = State.new(10)
    local runs = 0
    local cleanups = {}

    local memo = Memo.new(function(m)
      runs = runs + 1
      local value = m:d(gate) and m:d(a) or m:d(b)
      m:on_cleanup(function()
        cleanups[#cleanups + 1] = value
      end)
      return value
    end)
    local tree = SpokeTree.spawn(memo)

    assert.are.same(memo:now(), 1)
    gate:set(false)
    assert.are.same(memo:now(), 10)
    assert.are.same(runs, 2)

    a:set(99)
    assert.are.same(runs, 2)
    assert.are.same(memo:now(), 10)

    b:set(20)
    assert.are.same(memo:now(), 20)
    assert.are.same(runs, 3)
    assert.are.same(cleanups, { 1, 10 })

    tree:dispose()
    assert.are.same(cleanups, { 1, 10, 20 })
  end)

  it("same_computed_value_does_not_propagate", function()
    local input = State.new(1)
    local capped
    local dependent_runs = 0

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      capped = s:memo(function(m)
        local v = m:d(input)
        return v < 10 and v or 10
      end)
      s:call(TestEffect.new("inner", function(e)
        dependent_runs = dependent_runs + 1
        local _ = e:d(capped)
      end))
    end))

    assert.are.same(dependent_runs, 1)

    input:set(20)
    assert.are.same(capped:now(), 10)
    assert.are.same(dependent_runs, 2)

    input:set(30)
    assert.are.same(capped:now(), 10)
    assert.are.same(dependent_runs, 2)

    tree:dispose()
  end)

  it("cleanup_runs_before_rerun", function()
    local src = State.new(0)
    local log = {}

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      s:memo(function(m)
        local v = m:d(src)
        log[#log + 1] = "compute:" .. v
        m:on_cleanup(function()
          log[#log + 1] = "cleanup:" .. v
        end)
        return v
      end)
    end))

    src:set(1)

    assert.are.same(log, { "compute:0", "cleanup:0", "compute:1" })
    tree:dispose()
  end)

  it("recompute_propagates_to_dependent_effect", function()
    local log = {}
    local src = State.new(0)

    local tree = SpokeTree.spawn(TestEffect.new("outer", function(s)
      log[#log + 1] = "outer"
      local memo = s:memo(function(m)
        local v = m:d(src)
        log[#log + 1] = "memo:" .. v
        return v * 2
      end)
      s:call(TestEffect.new("inner", function(e)
        log[#log + 1] = "inner:" .. e:d(memo)
      end))
    end))

    assert.are.same(log, { "outer", "memo:0", "inner:0" })

    log = {}
    src:set(3)

    assert.are.same(log, { "memo:3", "inner:6" })
    tree:dispose()
  end)

  it("named_memo", function()
    local src = State.new(1)
    local memo

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      memo = s:memo("doubler", function(m)
        return m:d(src) * 2
      end)
    end))

    assert.are.same(memo.name, "doubler")
    assert.are.same(memo:now(), 2)
    tree:dispose()
  end)

  it("static_trigger_reruns_memo", function()
    local trigger = Trigger.new()
    local runs = 0
    local memo

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      memo = s:memo("count", function(m)
        runs = runs + 1
        return runs
      end, trigger)
    end))

    assert.are.same(runs, 1)
    assert.are.same(memo:now(), 1)

    trigger:invoke()
    assert.are.same(runs, 2)
    assert.are.same(memo:now(), 2)

    tree:dispose()
  end)

  it("static_triggers_as_array", function()
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0
    local memo

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      memo = s:memo("count", function(m)
        runs = runs + 1
        return runs
      end, { t1, t2 })
    end))

    assert.are.same(runs, 1)

    t1:invoke()
    assert.are.same(runs, 2)

    t2:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("subscribe_notifies_on_value_change", function()
    local src = State.new(0)
    local memo
    local values = {}

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      memo = s:memo(function(m)
        return m:d(src)
      end)
    end))

    local handle = memo:subscribe(function(v)
      values[#values + 1] = v
    end)

    src:set(1)
    src:set(2)

    assert.are.same(values, { 1, 2 })

    handle:dispose()
    src:set(3)
    assert.are.same(values, { 1, 2 })

    tree:dispose()
  end)

  it("unsubscribe_by_function", function()
    local src = State.new(0)
    local memo
    local values = {}

    local tree = SpokeTree.spawn(TestEffect.new("root", function(s)
      memo = s:memo(function(m)
        return m:d(src)
      end)
    end))

    local function on_change(v)
      values[#values + 1] = v
    end
    memo:subscribe(on_change)

    src:set(1)
    memo:unsubscribe(on_change)
    src:set(2)

    assert.are.same(values, { 1 })
    tree:dispose()
  end)

  it("direct_constructor_with_name_and_triggers", function()
    local trigger = Trigger.new()
    local src = State.new(1)
    local runs = 0
    local memo = Memo.new("direct", function(m)
      runs = runs + 1
      return m:d(src) * 3 + runs
    end, trigger)

    local tree = SpokeTree.spawn(memo)

    assert.are.same(memo.name, "direct")
    assert.are.same(runs, 1)
    assert.are.same(memo:now(), 4)

    trigger:invoke()
    assert.are.same(runs, 2)
    assert.are.same(memo:now(), 5)

    src:set(2)
    assert.are.same(runs, 3)
    assert.are.same(memo:now(), 9)

    tree:dispose()
  end)

  it("direct_constructor_with_multiple_static_triggers", function()
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0
    local memo = Memo.new(function(m)
      runs = runs + 1
      return runs
    end, t1, t2)

    local tree = SpokeTree.spawn(memo)

    assert.are.same(runs, 1)

    t1:invoke()
    assert.are.same(runs, 2)

    t2:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

-- #42: upstream Memo tolerates a null selector as a no-op; a nil-selector
-- memo must construct, run, and expose nil without error.
  it("nil_selector_memo_is_a_noop", function()
    local tree = SpokeTree.spawn(Memo.new("nil-selector", nil))
    assert.is_nil(tree.fault)
    tree:dispose()
  end)

  it("tick_builder_from_run_1_is_sealed_during_run_2_without_mutations", function()
    local src = State.new(1)
    local builders = {}
    local observed = {}
    local memo
    memo = Memo.new(function(m)
      builders[#builders + 1] = m
      local value = m:d(src)
      if #builders == 2 then
        local first = builders[1]
        local probe_src = State.new(7)
        local attachments_before = #memo._attachments
        assert_sealed(function() first:d(probe_src) end)
        assert_sealed(function() first:on_cleanup(function() end) end)
        observed.no_subscription = #probe_src._trigger._subs == 0
        observed.attachments_unchanged = #memo._attachments == attachments_before
      end
      return value
    end)
    local tree = SpokeTree.spawn(memo)
    assert.are.same(#builders, 1)
    assert_sealed(function() builders[1]:d(src) end)
    assert_sealed(function() builders[1]:on_cleanup(function() end) end)
    src:set(2)
    assert.are.same(#builders, 2)
    assert.is_true(observed.no_subscription)
    assert.is_true(observed.attachments_unchanged)
    assert.are.same(memo:now(), 2)
    assert_sealed(function() builders[2]:on_cleanup(function() end) end)
    tree:dispose()
  end)

  it("selector_error_seals_memo_builder_and_preserves_fault", function()
    local src = State.new(1)
    local should_fail = false
    local builders = {}
    local memo
    memo = Memo.new(function(m)
      builders[#builders + 1] = m
      local value = m:d(src)
      if should_fail then
        error("memo-selector-boom")
      end
      return value
    end)
    local tree = SpokeTree.spawn_manual(memo)
    tree:flush()
    assert.is_nil(memo.fault)
    assert.are.same(#builders, 1)
    tree._log_error = function() end
    should_fail = true
    local probe_src = State.new(2)
    local attachments_before = #memo._attachments
    src:set(2)
    tree:flush()
    assert.is_not_nil(memo.fault)
    assert.is_truthy(tostring(memo.fault.cause):find("memo-selector-boom", 1, true))
    assert.is_not_nil(tree.fault)
    local failing = builders[2]
    assert.is_not_nil(failing)
    assert_sealed(function() failing:d(probe_src) end)
    assert_sealed(function() failing:on_cleanup(function() end) end)
    assert.are.same(#probe_src._trigger._subs, 0)
    assert.are.same(#memo._attachments, attachments_before)
    tree:dispose()
  end)

  it("nested_memo_window_uses_independent_builder_and_seals_on_error", function()
    local src = State.new(7)
    local memo
    local outer_seen
    local inner_seen
    local inner_err_seen
    local inner_err_ok = true
    local inner_after_err_result
    local outer_mutated_after_pop = false
    local outer_in_inner_ok = true
    local outer_after_inner_err = false
    memo = Memo.new(function(m)
      local v = m:d(src)
      if outer_seen ~= nil then
        return v
      end
      outer_seen = m
      local inner_ok = EpochFrame.run(memo, "Tick", function(inner_m)
        inner_seen = inner_m
        outer_in_inner_ok = pcall(function() m:d(src) end)
        inner_m:on_cleanup(function() end)
      end)
      assert.is_true(inner_ok)
      local sealed_before_pop = pcall(function() inner_seen:on_cleanup(function() end) end)
      assert.is_false(sealed_before_pop)
      SpokeRuntime.pop()
      outer_mutated_after_pop = pcall(function() m:on_cleanup(function() end) end)
      local inner_err_builder
      local ok2, err2 = EpochFrame.run(memo, "Tick", function(in_b)
        inner_err_builder = in_b
        in_b:on_cleanup(function() end)
        error("inner-memo-boom")
      end)
      inner_err_seen = inner_err_builder
      inner_err_ok = ok2
      inner_after_err_result = err2
      SpokeRuntime.pop()
      outer_after_inner_err = pcall(function() return m:d(src) end)
      return m:d(src)
    end)
    local tree = SpokeTree.spawn(memo)
    tree:dispose()
    assert.is_not_nil(outer_seen)
    assert.is_not_nil(inner_seen)
    assert.is_false(rawequal(outer_seen, inner_seen))
    assert.is_false(outer_in_inner_ok)
    assert.is_true(outer_mutated_after_pop)
    assert.is_false(inner_err_ok)
    assert.is_truthy(tostring(inner_after_err_result):find("inner-memo-boom", 1, true))
    assert.is_true(outer_after_inner_err)
    assert.is_not_nil(inner_err_seen)
    assert.is_false(rawequal(inner_err_seen, outer_seen))
    assert_sealed(function() outer_seen:d(src) end)
    assert_sealed(function() inner_seen:on_cleanup(function() end) end)
    assert_sealed(function() inner_err_seen:on_cleanup(function() end) end)
  end)

end)
