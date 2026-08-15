-- s:coroutine 扩展测试
local lu = require("luaunit")
local Effect = require("src.spoke.reactive.effect")
local SpokeTree = require("src.spoke.runtime.spoke_tree")

local GameTick = require("examples.base_defence.game_tick")
require("examples.base_defence.coroutine")

TestCoroutine = {}

function TestCoroutine.test_coroutine_resumes_each_tick()
  local tick = GameTick.new()
  local log = {}

  local tree = SpokeTree.spawn(Effect.new("root", function(s)
    s:coroutine(tick, function(yield)
      log[#log + 1] = "start"
      yield()
      log[#log + 1] = "tick1"
      yield()
      log[#log + 1] = "tick2"
    end)
  end))

  lu.assertEquals(log, { "start" })

  tick:tick(0.1)
  lu.assertEquals(log, { "start", "tick1" })

  tick:tick(0.1)
  lu.assertEquals(log, { "start", "tick1", "tick2" })

  tick:tick(0.1)
  lu.assertEquals(log, { "start", "tick1", "tick2" })

  tree:dispose()
end

function TestCoroutine.test_wait_seconds_resumes_after_elapsed_time()
  local tick = GameTick.new(0.1)
  local log = {}

  local tree = SpokeTree.spawn(Effect.new("root", function(s)
    s:coroutine(tick, function(yield, wait_seconds)
      log[#log + 1] = "a"
      wait_seconds(0.25)
      log[#log + 1] = "b"
      yield()
      log[#log + 1] = "c"
    end)
  end))

  lu.assertEquals(log, { "a" })

  tick:advance(0.2)
  lu.assertEquals(log, { "a" })

  tick:tick(0.1)
  lu.assertEquals(log, { "a", "b" })

  tick:tick(0.1)
  lu.assertEquals(log, { "a", "b", "c" })

  tree:dispose()
end

function TestCoroutine.test_wait_seconds_can_span_multiple_ticks()
  local tick = GameTick.new(0.1)
  local resumed = 0

  local tree = SpokeTree.spawn(Effect.new("root", function(s)
    s:coroutine(tick, function(_, wait_seconds)
      resumed = resumed + 1
      wait_seconds(0.35)
      resumed = resumed + 1
    end)
  end))

  lu.assertEquals(resumed, 1)

  tick:advance(0.3)
  lu.assertEquals(resumed, 1)

  tick:tick(0.1)
  lu.assertEquals(resumed, 2)

  tree:dispose()
end

function TestCoroutine.test_stop_on_unload()
  local tick = GameTick.new(0.1)
  local count = 0

  local tree = SpokeTree.spawn(Effect.new("root", function(s)
    s:coroutine(tick, function(yield)
      while true do
        count = count + 1
        yield()
      end
    end)
  end))

  lu.assertEquals(count, 1)

  tick:tick(0.1)
  tick:tick(0.1)
  lu.assertEquals(count, 3)

  tree:dispose()

  tick:tick(0.1)
  tick:tick(0.1)
  lu.assertEquals(count, 3)
end

function TestCoroutine.test_coroutine_error_becomes_effect_fault()
  local tick = GameTick.new(0.1)

  local tree = SpokeTree.spawn(Effect.new("root", function(s)
    s:coroutine(tick, function()
      error("boom")
    end)
  end))

  lu.assertNotNil(tree.fault)
  lu.assertStrContains(tostring(tree.fault), "boom")

  tree:dispose()
end

function TestCoroutine.test_coroutine_body_can_be_a_thread()
  local tick = GameTick.new(0.1)
  local log = {}

  local co = coroutine.create(function(yield)
    log[#log + 1] = "thread"
    yield()
    log[#log + 1] = "resume"
  end)

  local tree = SpokeTree.spawn(Effect.new("root", function(s)
    s:coroutine(tick, co)
  end))

  lu.assertEquals(log, { "thread" })

  tick:tick(0.1)
  lu.assertEquals(log, { "thread", "resume" })

  tree:dispose()
end

function TestCoroutine.test_yield_and_wait_passed_on_every_resume()
  local tick = GameTick.new(0.1)
  local identities = {}

  local tree = SpokeTree.spawn(Effect.new("root", function(s)
    s:coroutine(tick, function(yield, wait_seconds)
      identities[#identities + 1] = type(yield) .. "/" .. type(wait_seconds)
      yield()
      identities[#identities + 1] = type(yield) .. "/" .. type(wait_seconds)
      wait_seconds(0.05)
      identities[#identities + 1] = type(yield) .. "/" .. type(wait_seconds)
    end)
  end))

  lu.assertEquals(identities, { "function/function" })

  tick:tick(0.1)
  lu.assertEquals(identities, { "function/function", "function/function" })

  tick:tick(0.1)
  lu.assertEquals(identities, { "function/function", "function/function", "function/function" })

  tree:dispose()
end
