local State = require("common.packages.spoke.reactive.state")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")

describe("State", function()

  it("new_no_args_has_nil_initial_value", function()
    local state = State.new()
    assert.is_nil(state:now())
  end)

  it("new_with_initial_value", function()
    local state = State.new(1)
    assert.are.same(state:now(), 1)
  end)

  it("new_single_string_is_initial_value_not_name", function()
    local state = State.new("hello")
    assert.are.same(state:now(), "hello")
    assert.is_nil(state.name)
  end)

  it("new_named_with_initial_value", function()
    local state = State.new("counter", 5)
    assert.are.same(state.name, "counter")
    assert.are.same(state:now(), 5)
  end)

  it("new_named_nil_initial_requires_both_args", function()
    local state = State.new("empty", nil)
    assert.are.same(state.name, "empty")
    assert.is_nil(state:now())
  end)

  it("new_with_equals_function", function()
    local state = State.new(0, function(a, b)
      return math.abs(a - b) < 2
    end)
    assert.are.same(state:now(), 0)
  end)

  it("named_creates_named_state_unambiguously_for_strings_and_equals", function()
    local state = State.named("label", "hello", function(a, b)
      return a:lower() == b:lower()
    end)
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    assert.are.same(state.name, "label")
    assert.are.same(state:now(), "hello")

    state:set("HELLO")
    assert.are.same(calls, 0)

    state:set("world")
    assert.are.same(calls, 1)
    assert.are.same(state:now(), "world")
    handle:dispose()
  end)

  it("named_rejects_non_string_name", function()
    assert.has_error(function()
      State.named(123, "hello")
    end)
  end)

  it("set_same_value_does_not_notify", function()
    local state = State.new(1)
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    state:set(1)

    assert.are.same(calls, 0)
    handle:dispose()
  end)

  it("set_different_value_notifies", function()
    local state = State.new(1)
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    state:set(2)
    state:set(2)
    state:set(3)

    assert.are.same(calls, 2)
    handle:dispose()
  end)

  it("set_same_reference_does_not_notify", function()
    local inst = {}
    local state = State.new(inst)
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    state:set(inst)

    assert.are.same(calls, 0)
    handle:dispose()
  end)

  it("set_different_reference_notifies", function()
    local state = State.new({})
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    state:set({})

    assert.are.same(calls, 1)
    handle:dispose()
  end)

  it("set_nil_to_nil_does_not_notify", function()
    local state = State.new(nil)
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    state:set(nil)

    assert.are.same(calls, 0)
    handle:dispose()
  end)

  it("update_applies_setter_to_current_value", function()
    local state = State.new(5)
    local observed = 0
    local handle = state:subscribe(function(v)
      observed = v
    end)

    state:update(function(x)
      return x * 2
    end)

    assert.are.same(state:now(), 10)
    assert.are.same(observed, 10)
    handle:dispose()
  end)

  it("update_nil_setter_is_no_op", function()
    local state = State.new(5)
    local notified = false
    local handle = state:subscribe(function()
      notified = true
    end)

    state:update(nil)

    assert.are.same(state:now(), 5)
    assert.is_false(notified)
    handle:dispose()
  end)

  it("initial_value_does_not_notify_subscribers", function()
    local state = State.new(1)
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    assert.are.same(calls, 0)
    assert.are.same(state:now(), 1)
    handle:dispose()
  end)

  it("subscribe_notifies_with_new_value_on_change", function()
    local state = State.new(1)
    local observed = {}
    local handle = state:subscribe(function(v)
      observed[#observed + 1] = v
    end)

    state:set(2)
    state:set(3)

    assert.are.same(observed, { 2, 3 })
    handle:dispose()
  end)

  it("unsubscribe_by_handle_stops_notifications", function()
    local state = State.new(1)
    local count = 0
    local handle = state:subscribe(function()
      count = count + 1
    end)

    state:set(2)
    handle:dispose()
    state:set(3)

    assert.are.same(count, 1)
  end)

  it("unsubscribe_by_action_stops_notifications", function()
    local state = State.new(1)
    local count = 0
    local function handler()
      count = count + 1
    end
    state:subscribe(handler)

    state:set(2)
    state:unsubscribe(handler)
    state:set(3)

    assert.are.same(count, 1)
  end)

  it("multiple_subscribers_notified_in_order", function()
    local state = State.new(0)
    local order = {}
    local ha = state:subscribe(function()
      order[#order + 1] = "a"
    end)
    local hb = state:subscribe(function()
      order[#order + 1] = "b"
    end)

    state:set(1)

    assert.are.same(order, { "a", "b" })
    ha:dispose()
    hb:dispose()
  end)

  it("custom_equals_suppresses_notifications", function()
    local state = State.new({ x = 0 }, function(a, b)
      return a.x == b.x
    end)
    local calls = 0
    local handle = state:subscribe(function()
      calls = calls + 1
    end)

    state:set({ x = 0 })
    assert.are.same(calls, 0)

    state:set({ x = 1 })
    assert.are.same(calls, 1)
    handle:dispose()
  end)

  it("subscriber_error_does_not_stop_later_subscribers", function()
    local state = State.new(0)
    local second_fired = false
    local previous_logger = SpokeError.log
    local logged = 0
    SpokeError.log = function()
      logged = logged + 1
    end

    local h1 = state:subscribe(function()
      error("boom")
    end)
    local h2 = state:subscribe(function()
      second_fired = true
    end)

    state:set(1)

    SpokeError.log = previous_logger
    assert.is_true(second_fired)
    assert.are.same(logged, 1)
    h1:dispose()
    h2:dispose()
  end)

  it("setting_state_from_subscriber_is_queued_and_batches", function()
    local state = State.new(0)
    local observations = {}
    local handle = state:subscribe(function(v)
      observations[#observations + 1] = v
      if v == 1 then
        state:set(2)
      end
    end)

    state:set(1)

    assert.are.same(observations, { 1, 2 })
    handle:dispose()
  end)

  it("state_changes_inside_runtime_batch_notify_subscribers_normally", function()
    local state = State.new(0)
    local observations = {}
    local handle = state:subscribe(function(v)
      observations[#observations + 1] = v
    end)

    SpokeRuntime.batch(function()
      state:set(1)
      state:set(2)
      state:set(3)
    end)

    assert.are.same(observations, { 1, 2, 3 })
    handle:dispose()
  end)

  it("subscriber_added_during_dispatch_is_not_notified_this_round", function()
    local state = State.new(0)
    local calls = 0
    local late_handle = nil
    local handle = state:subscribe(function()
      calls = calls + 1
      if calls == 1 then
        late_handle = state:subscribe(function()
          calls = calls + 1
        end)
      end
    end)

    state:set(1)
    assert.are.same(calls, 1)

    state:set(2)
    assert.are.same(calls, 3)
    handle:dispose()
    if late_handle then
      late_handle:dispose()
    end
  end)

  it("subscriber_removed_during_dispatch_still_fires_this_round", function()
    local state = State.new(0)
    local late_fired = 0
    local second = nil
    local first = state:subscribe(function()
      second:dispose()
    end)
    second = state:subscribe(function()
      late_fired = late_fired + 1
    end)

    state:set(1)
    assert.are.same(late_fired, 1)

    state:set(2)
    assert.are.same(late_fired, 1)
    first:dispose()
  end)

  it("unsubscribe_during_earlier_event_does_not_fire_on_queued_event", function()
    local state = State.new(0)
    local seen = {}
    local victim = nil
    local calls = 0
    local driver = state:subscribe(function(v)
      calls = calls + 1
      if calls == 1 then
        state:set(99)
        victim:dispose()
      end
    end)
    victim = state:subscribe(function(v)
      seen[#seen + 1] = v
    end)

    state:set(1)

    assert.are.same(seen, { 1 })
    driver:dispose()
  end)

  it("duplicate_subscriptions_of_same_fn_are_allowed", function()
    local state = State.new(0)
    local count = 0
    local function handler()
      count = count + 1
    end
    state:subscribe(handler)
    state:subscribe(handler)

    state:set(1)
    assert.are.same(count, 2)

    state:unsubscribe(handler)
    state:set(2)
    assert.are.same(count, 2)
  end)

end)
