local Computation = require("common.packages.spoke.reactive.computation")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")
local Memo = require("common.packages.spoke.reactive.memo")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")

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

end)
