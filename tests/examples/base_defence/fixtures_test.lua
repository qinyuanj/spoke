local lu = require("luaunit")

TestFixtures = {}

local fixtures = require("tests.examples.base_defence.fixtures")
local host = require("examples.base_defence.host_mock")
local base_host = require("examples.host_mock")
local GameTick = require("examples.base_defence.game_tick")

function TestFixtures:setUp()
  fixtures.reset_host()
end

-- reset_host 是完整契约的看门：任何测试改错 reset 逻辑，19 个文件会集体假红。
-- 这里断言它真正把场景 + 基础层时钟/队列 + 输入持久态一并归零。

function TestFixtures:test_reset_host_clears_scene_and_time()
  host.eui.node("HUD/Mode")
  host.entity.spawn("Enemy-1", { x = 1, y = 0, z = 1 })
  host.input.key_down("escape")
  host.input.set_pointer_over_ui(true)
  host.input.set_mouse_position({ x = 42, y = 42 })
  host.run(1.5)

  fixtures.reset_host()

  lu.assertEquals(next(host.eui.nodes), nil)
  lu.assertEquals(host.entity.next_id, 1)
  lu.assertFalse(host.input.get_key_down("escape"))
  lu.assertFalse(host.input.is_pointer_over_ui())
  lu.assertEquals(host.input.get_mouse_position().x, 0)
  lu.assertEquals(host.time, 0)
end

function TestFixtures:test_reset_host_does_not_shadow_host_time()
  host.run(3.0) -- host.time 经 __index 委托到底层，到达 3.0

  fixtures.reset_host()

  -- reset 走 base_host.reset() 在底层归零，而非直接赋 host.time；
  -- 断言 host 表上没有 shadow 值，且读值仍经 __index 委托得到 0。
  lu.assertNil(rawget(host, "time"))
  lu.assertEquals(host.time, 0)
end

function TestFixtures:test_reset_host_clears_pending_event_queue()
  local fired = false
  host.SetTimeOut(0.1, function() fired = true end)

  fixtures.reset_host()
  host.run(1.0)

  lu.assertFalse(fired)
  lu.assertEquals(base_host.time, 1.0) -- 空队列 pump 到 1.0，无回调触发
end

function TestFixtures:test_advance_ticks_game_tick()
  local ctx = { game_tick = GameTick.new(0.1) }
  fixtures.advance(ctx, 0.25)
  lu.assertEquals(ctx.game_tick:time(), 0.25)
end

function TestFixtures:test_advance_flushes_owned_manual_trees()
  local flushed = 0
  local fake_tree = { flush = function() flushed = flushed + 1 end }
  local ctx = { game_tick = GameTick.new(0.05), tree = fake_tree }

  fixtures.advance(ctx, 0.1)

  lu.assertEquals(flushed, 1)
end