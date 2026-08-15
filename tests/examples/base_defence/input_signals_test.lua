-- InputSignals 模块测试
local lu = require("luaunit")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local GameTick = require("examples.base_defence.game_tick")
local host = require("examples.base_defence.host_mock")
local InputSignals = require("examples.base_defence.input_signals")

TestInputSignals = {}

function TestInputSignals:setUp()
  host.input.reset_frame()
  host.input.set_mouse_world_point(nil)
end

function TestInputSignals:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.input.reset_frame()
  host.input.set_mouse_world_point(nil)
end

local function make_context(self)
  local game_tick = GameTick.new(0.05)
  local signals = InputSignals.new({ host = host, game_tick = game_tick })
  local tree = SpokeTree.spawn_manual(signals)
  tree:flush()
  self.tree = tree
  return {
    signals = signals,
    game_tick = game_tick,
  }
end

function TestInputSignals:test_requires_game_tick()
  lu.assertError(function()
    InputSignals.new({ host = host })
  end)
end

function TestInputSignals:test_left_click_invoked_on_tick_when_button_down()
  local ctx = make_context(self)
  local seen = 0
  ctx.signals.left_click:subscribe(function() seen = seen + 1 end)

  host.input.click_left({ x = 0, y = 0, z = 0 })
  lu.assertEquals(seen, 0)

  ctx.game_tick:tick(0.05)
  lu.assertEquals(seen, 1)
end

function TestInputSignals:test_right_click_invoked_on_tick_when_button_down()
  local ctx = make_context(self)
  local seen = 0
  ctx.signals.right_click:subscribe(function() seen = seen + 1 end)

  host.input.click_right({ x = 0, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  lu.assertEquals(seen, 1)
end

function TestInputSignals:test_no_click_without_button_down()
  local ctx = make_context(self)
  local left_seen = 0
  local right_seen = 0
  ctx.signals.left_click:subscribe(function() left_seen = left_seen + 1 end)
  ctx.signals.right_click:subscribe(function() right_seen = right_seen + 1 end)

  ctx.game_tick:tick(0.05)
  lu.assertEquals(left_seen, 0)
  lu.assertEquals(right_seen, 0)
end

function TestInputSignals:test_click_not_repeated_after_reset_frame()
  local ctx = make_context(self)
  local seen = 0
  ctx.signals.left_click:subscribe(function() seen = seen + 1 end)

  host.input.click_left({ x = 0, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  lu.assertEquals(seen, 1)

  host.input.reset_frame()
  ctx.game_tick:tick(0.05)
  lu.assertEquals(seen, 1)
end

function TestInputSignals:test_mouse_point_syncs_each_tick()
  local ctx = make_context(self)

  lu.assertNil(ctx.signals.view.mouse_point:now())

  host.input.set_mouse_world_point({ x = 1, y = 2, z = 3 })
  ctx.game_tick:tick(0.05)
  lu.assertEquals(ctx.signals.view.mouse_point:now(), { x = 1, y = 2, z = 3 })

  host.input.set_mouse_world_point({ x = 4, y = 5, z = 6 })
  ctx.game_tick:tick(0.05)
  lu.assertEquals(ctx.signals.view.mouse_point:now(), { x = 4, y = 5, z = 6 })
end

function TestInputSignals:test_mouse_point_keeps_nil_when_host_returns_nil()
  local ctx = make_context(self)

  host.input.set_mouse_world_point(nil)
  ctx.game_tick:tick(0.05)
  lu.assertNil(ctx.signals.view.mouse_point:now())
end

function TestInputSignals:test_click_and_mouse_point_on_same_tick()
  local ctx = make_context(self)
  local click_pos = nil
  ctx.signals.left_click:subscribe(function() click_pos = ctx.signals.view.mouse_point:now() end)

  host.input.click_left({ x = 7, y = 0, z = 8 })
  host.input.set_mouse_world_point({ x = 7, y = 0, z = 8 })
  ctx.game_tick:tick(0.05)

  lu.assertEquals(click_pos, { x = 7, y = 0, z = 8 })
end
