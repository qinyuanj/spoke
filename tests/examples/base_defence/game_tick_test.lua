-- game_tick 驱动器测试
local lu = require("luaunit")
local GameTick = require("examples.base_defence.game_tick")

TestGameTick = {}

function TestGameTick.test_starts_at_zero()
  local tick = GameTick.new()
  lu.assertEquals(tick:time(), 0)
end

function TestGameTick.test_tick_advances_time_and_dispatches_listeners()
  local tick = GameTick.new()
  local received = {}

  tick:listen(function(dt)
    received[#received + 1] = dt
  end)

  tick:tick(0.1)
  tick:tick(0.05)

  lu.assertAlmostEquals(tick:time(), 0.15, 1e-9)
  lu.assertEquals(#received, 2)
  lu.assertAlmostEquals(received[1], 0.1, 1e-9)
  lu.assertAlmostEquals(received[2], 0.05, 1e-9)
end

function TestGameTick.test_listen_returns_unlisten_handle()
  local tick = GameTick.new()
  local calls = 0

  local unlisten = tick:listen(function()
    calls = calls + 1
  end)

  tick:tick(0.1)
  unlisten()
  tick:tick(0.1)
  unlisten() -- 幂次调用安全
  tick:tick(0.1)

  lu.assertEquals(calls, 1)
end

function TestGameTick.test_advance_steps_with_default_interval()
  local tick = GameTick.new(0.1)
  local dts = {}

  tick:listen(function(dt)
    dts[#dts + 1] = dt
  end)

  tick:advance(0.35)

  lu.assertAlmostEquals(tick:time(), 0.35, 1e-9)
  lu.assertEquals(#dts, 4)
  for i = 1, 3 do
    lu.assertAlmostEquals(dts[i], 0.1, 1e-9)
  end
  lu.assertAlmostEquals(dts[4], 0.05, 1e-9)
end

function TestGameTick.test_advance_uses_explicit_step_dt()
  local tick = GameTick.new()
  local dts = {}

  tick:listen(function(dt)
    dts[#dts + 1] = dt
  end)

  tick:advance(0.3, 0.12)

  lu.assertAlmostEquals(tick:time(), 0.3, 1e-9)
  lu.assertEquals(#dts, 3)
  lu.assertAlmostEquals(dts[1], 0.12, 1e-9)
  lu.assertAlmostEquals(dts[2], 0.12, 1e-9)
  lu.assertAlmostEquals(dts[3], 0.06, 1e-9)
end

function TestGameTick.test_advance_without_default_interval_errors()
  local tick = GameTick.new()
  lu.assertError(function()
    tick:advance(0.1)
  end)
end

function TestGameTick.test_multiple_listeners_dispatch_in_registration_order()
  local tick = GameTick.new()
  local log = {}

  tick:listen(function()
    log[#log + 1] = "a"
  end)
  tick:listen(function()
    log[#log + 1] = "b"
  end)

  tick:tick(0.01)

  lu.assertEquals(log, { "a", "b" })
end

function TestGameTick.test_listener_added_during_dispatch_is_deferred()
  local tick = GameTick.new()
  local calls = 0

  local inner
  tick:listen(function()
    calls = calls + 1
    if not inner then
      inner = tick:listen(function()
        calls = calls + 1
      end)
    end
  end)

  tick:tick(0.1)
  lu.assertEquals(calls, 1)

  tick:tick(0.1)
  lu.assertEquals(calls, 3)
end
