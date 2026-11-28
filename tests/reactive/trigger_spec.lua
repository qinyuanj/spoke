local Trigger = require("common.packages.spoke.reactive.trigger")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local Effect = require("common.packages.spoke.reactive.effect")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")

describe("Trigger", function()

  it("new_creates_a_trigger", function()
    local t = Trigger.new()
    assert.is_not_nil(t)
    assert.are.same(type(t.subscribe), "function")
    assert.are.same(type(t.unsubscribe), "function")
    assert.are.same(type(t.invoke), "function")
  end)


  it("fires_all_subscribers", function()
    local t = Trigger.new()
    local a, b = 0, 0
    t:subscribe(function() a = a + 1 end)
    t:subscribe(function() b = b + 1 end)
    t:invoke()
    t:invoke()
    assert.are.same(a, 2)
    assert.are.same(b, 2)
  end)

  it("unsubscribe_by_handle_stops_further_invocations", function()
    local t = Trigger.new()
    local count = 0
    local handle = t:subscribe(function() count = count + 1 end)
    t:invoke()
    handle:dispose()
    t:invoke()
    assert.are.same(count, 1)
  end)

  it("unsubscribe_by_action_removes_matching_subscriptions", function()
    local t = Trigger.new()
    local count = 0
    local function handler() count = count + 1 end
    t:subscribe(handler)
    t:invoke()
    t:unsubscribe(handler)
    t:invoke()
    assert.are.same(count, 1)
  end)

  it("duplicate_subscriptions_of_same_fn_are_allowed", function()
    local t = Trigger.new()
    local count = 0
    local function handler() count = count + 1 end
    t:subscribe(handler)
    t:subscribe(handler)
    t:invoke()
    assert.are.same(count, 2)
    t:unsubscribe(handler)
    t:invoke()
    assert.are.same(count, 2)
  end)

  it("fires_in_subscription_order_with_gaps_from_unsubscribes", function()
    local t = Trigger.new()
    local order = {}
    local handles = {}
    for i = 1, 200 do
      local n = i
      handles[i] = t:subscribe(function() order[#order + 1] = n end)
    end
    for i = 1, 200, 2 do
      handles[i]:dispose()
    end
    t:invoke()
    local expected = {}
    for i = 2, 200, 2 do
      expected[#expected + 1] = i
    end
    assert.are.same(order, expected)
  end)

  it("churn_without_invoking_still_delivers_to_live_subscribers", function()
    local t = Trigger.new()
    local hits = 0
    local resident = t:subscribe(function() hits = hits + 1 end)
    for i = 1, 5000 do
      local h = t:subscribe(function() hits = hits + 100 end)
      h:dispose()
    end
    t:invoke()
    assert.are.same(hits, 1)
  end)

  it("subscribe_compacts_tombstones_when_needed", function()
    local t = Trigger.new()
    local hits = 0
    -- Create many tombstones without ever invoking.
    for i = 1, 100 do
      local h = t:subscribe(function() hits = hits + 1 end)
      h:dispose()
    end
    local live = t:subscribe(function() hits = hits + 1 end)
    t:invoke()
    assert.are.same(hits, 1)
    live:dispose()
  end)

  it("subscriber_added_during_invoke_is_not_notified_this_round", function()
    local t = Trigger.new()
    local calls = 0
    local late_sub = nil
    t:subscribe(function()
      calls = calls + 1
      if calls == 1 then
        late_sub = t:subscribe(function() calls = calls + 1 end)
      end
    end)
    t:invoke()
    assert.are.same(calls, 1)
    t:invoke()
    assert.are.same(calls, 3)
    if late_sub then late_sub:dispose() end
  end)

  it("unsubscribed_during_invoke_still_fires_this_round", function()
    local t = Trigger.new()
    local late_fired = 0
    local second = nil
    local first = t:subscribe(function()
      if second then second:dispose() end
    end)
    second = t:subscribe(function() late_fired = late_fired + 1 end)
    t:invoke()
    assert.are.same(late_fired, 1)
    t:invoke()
    assert.are.same(late_fired, 1)
    first:dispose()
  end)

  it("unsubscribed_during_earlier_event_does_not_fire_on_queued_event", function()
    local t = Trigger.new()
    local seen = {}
    local victim = nil
    local calls = 0
    local driver = t:subscribe(function(v)
      calls = calls + 1
      if calls == 1 then
        t:invoke(99)
        victim:dispose()
      end
    end)
    victim = t:subscribe(function(v) seen[#seen + 1] = v end)
    t:invoke(1)
    assert.are.same(seen, { 1 })
    driver:dispose()
  end)

  it("mass_unsubscribe_then_subscribe_during_dispatch_delivers_to_dispatch_start_set", function()
    local t = Trigger.new()
    local handles = {}
    local survivors_fired = 0
    local added_fired = 0
    local first = t:subscribe(function()
      for i = 100, #handles do
        handles[i]:dispose()
      end
      handles[#handles + 1] = t:subscribe(function() added_fired = added_fired + 1 end)
    end)
    for i = 1, 1000 do
      handles[i] = t:subscribe(function() survivors_fired = survivors_fired + 1 end)
    end
    t:invoke()
    assert.are.same(survivors_fired, 1000)
    assert.are.same(added_fired, 0)
    first:dispose()
    for _, h in ipairs(handles) do h:dispose() end
  end)

  it("payload_subscriber_receives_payload", function()
    local t = Trigger.new()
    local seen = nil
    t:subscribe(function(v) seen = v end)
    t:invoke(42)
    assert.are.same(seen, 42)
  end)

  it("no_payload_subscriber_is_notified_on_payload_invoke", function()
    local t = Trigger.new()
    local ran = false
    t:subscribe(function() ran = true end)
    t:invoke(7)
    assert.is_true(ran)
  end)

  it("reentrant_invoke_is_queued_fifo", function()
    local t = Trigger.new()
    local seen = {}
    local calls = 0
    t:subscribe(function(v)
      seen[#seen + 1] = v
      calls = calls + 1
      if calls == 1 then
        t:invoke(99)
      end
    end)
    t:invoke(1)
    assert.are.same(seen, { 1, 99 })
  end)

  it("subscriber_error_is_swallowed_and_later_subscribers_still_fire", function()
    local t = Trigger.new()
    local second = false
    local logged = 0
    local previous_log = SpokeError.log
    SpokeError.log = function(message, cause)
      logged = logged + 1
    end
    t:subscribe(function() error("boom") end)
    t:subscribe(function() second = true end)
    t:invoke()
    SpokeError.log = previous_log
    assert.is_true(second)
    assert.are.same(logged, 1)
  end)


-- #38: batched notifications — a trigger subscriber writing two States must
-- be observable by a dependent effect only as the final combined value,
-- never as an intermediate (partial) state.
  it("batched_mutations_observe_only_final_combination", function()
    local a = State.new(0)
    local b = State.new(0)
    local t = Trigger.new()
    local observed = {}

    t:subscribe(function()
      a:set(10)
      b:set(30)
    end)

    local tree = SpokeTree.spawn(Effect.new("watcher", function(s)
      observed[#observed + 1] = { s:d(a), s:d(b) }
    end))

    assert.are.same(observed, { { 0, 0 } })

    t:invoke()

    assert.are.same(observed, { { 0, 0 }, { 10, 30 } },
      "dependent effect observes only the final combined value")

    tree:dispose()
  end)

-- #38: batched notifications — multiple writes to the same State inside one
-- batch merge into a single observation of the final value.
  it("same_state_multi_write_merges_to_single_observation", function()
    local a = State.new(0)
    local t = Trigger.new()
    local observed = {}

    t:subscribe(function()
      a:set(1)
      a:set(2)
      a:set(3)
    end)

    local tree = SpokeTree.spawn(Effect.new("watcher", function(s)
      observed[#observed + 1] = s:d(a)
    end))

    t:invoke()

    assert.are.same(observed, { 0, 3 },
      "same-State writes merge into one observation of the final value")

    tree:dispose()
  end)

  it("dispatch_does_not_retain_unsubscribed_callbacks_after_invoke", function()
    local t = Trigger.new()
    local weak = setmetatable({}, { __mode = "v" })

    do
      local upvalue_token = { label = "panel" }
      weak.token = upvalue_token
      local handle
      handle = t:subscribe(function()
        local _ = upvalue_token
        handle:dispose()
      end)
      weak.fn = handle
    end

    t:invoke()
    weak.fn = nil
    collectgarbage("collect")
    collectgarbage("collect")

    assert.is_nil(weak.token)
  end)

  it("repeated_and_reentrant_invokes_preserve_fifo_after_queue_drain", function()
    local t = Trigger.new()
    local log = {}

    t:subscribe(function(v)
      log[#log + 1] = v
      if v == 1 then
        t:invoke(2)
        t:invoke(3)
      end
    end)

    for round = 0, 9 do
      t:invoke(1)
      assert.are.same(#log, (round + 1) * 3)
      assert.are.same(log[round * 3 + 1], 1)
      assert.are.same(log[round * 3 + 2], 2)
      assert.are.same(log[round * 3 + 3], 3)
    end
  end)

end)
