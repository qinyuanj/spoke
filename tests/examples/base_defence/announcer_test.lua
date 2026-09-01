-- Announcer 模块测试：波次警告闪烁 + 屏幕消息定时消失
local lu = require("luaunit")
local spoke = require("src.spoke")
local State = spoke.State
local Trigger = spoke.Trigger
local SpokeTree = spoke.SpokeTree
local host = require("examples.base_defence.host_mock")
local GameTick = require("examples.base_defence.game_tick")
local Announcer = require("examples.base_defence.announcer")

TestAnnouncer = {}

function TestAnnouncer:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

function TestAnnouncer:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.1)
  local game_state = {
    mode = State.new("Playing"),
  }
  local wave_director = {
    wave = State.new({ number = 1, front = "None", starts_in = 8 }),
    wave_started = Trigger.new("wave_started"),
    wave_defeated = Trigger.new("wave_defeated"),
  }
  local announcer = Announcer.new({
    host = host,
    game_state = game_state,
    wave_director = wave_director,
    game_tick = game_tick,
    wave_warning_blink_time = opts.wave_warning_blink_time or 0.5,
    onscreen_message_time = opts.onscreen_message_time or 4,
  })
  local tree = SpokeTree.spawn_manual(announcer)
  tree:flush()
  self.tree = tree
  return {
    tree = tree,
    game_tick = game_tick,
    game_state = game_state,
    wave_director = wave_director,
    announcer = announcer,
  }
end

local function advance_and_flush(ctx, seconds)
  ctx.game_tick:advance(seconds)
  ctx.tree:flush()
end

function TestAnnouncer:test_creates_onscreen_and_four_warning_nodes_hidden()
  local ctx = make_context(self)

  lu.assertEquals(host.eui.nodes["announce/onscreen"].text, "")
  lu.assertFalse(host.eui.nodes["announce/warning/north"].visible)
  lu.assertFalse(host.eui.nodes["announce/warning/east"].visible)
  lu.assertFalse(host.eui.nodes["announce/warning/south"].visible)
  lu.assertFalse(host.eui.nodes["announce/warning/west"].visible)
end

function TestAnnouncer:test_wave_warning_blinks_for_revealed_front()
  local ctx = make_context(self)
  local south = host.eui.nodes["announce/warning/south"]

  ctx.wave_director.wave:set({ number = 1, front = "South", starts_in = 3 })
  ctx.tree:flush()

  lu.assertTrue(south.visible)
  lu.assertFalse(host.eui.nodes["announce/warning/north"].visible)

  ctx.game_tick:tick(0.5)
  ctx.tree:flush()
  lu.assertFalse(south.visible)

  ctx.game_tick:tick(0.5)
  ctx.tree:flush()
  lu.assertTrue(south.visible)

  -- 开打后警告条隐藏。
  ctx.wave_director.wave:set({ number = 1, front = "South", starts_in = 0 })
  ctx.tree:flush()
  lu.assertFalse(south.visible)
end

function TestAnnouncer:test_wave_warning_only_while_playing()
  local ctx = make_context(self)
  local south = host.eui.nodes["announce/warning/south"]

  ctx.wave_director.wave:set({ number = 1, front = "South", starts_in = 3 })
  ctx.tree:flush()
  lu.assertTrue(south.visible)

  ctx.game_state.mode:set("Victory")
  ctx.tree:flush()
  lu.assertFalse(south.visible)
end

function TestAnnouncer:test_wave_started_flash_message_then_clears()
  local ctx = make_context(self)
  local onscreen = host.eui.nodes["announce/onscreen"]

  ctx.wave_director.wave_started:invoke({ number = 2, front = "South", starts_in = 0 })
  ctx.tree:flush()
  lu.assertEquals(onscreen.text, "Wave 2 Incoming\nHarvesters Paused")

  ctx.game_tick:advance(3.9)
  lu.assertEquals(onscreen.text, "Wave 2 Incoming\nHarvesters Paused")

  ctx.game_tick:tick(0.2)
  lu.assertEquals(onscreen.text, "")
end

function TestAnnouncer:test_wave_defeated_replaces_previous_message()
  local ctx = make_context(self)
  local onscreen = host.eui.nodes["announce/onscreen"]

  ctx.wave_director.wave_started:invoke({ number = 1, front = "South", starts_in = 0 })
  ctx.tree:flush()
  lu.assertEquals(onscreen.text, "Wave 1 Incoming\nHarvesters Paused")

  ctx.wave_director.wave_defeated:invoke({ number = 1, front = "South", starts_in = 0 })
  ctx.tree:flush()
  lu.assertEquals(onscreen.text, "Wave 1 Defeated")

  ctx.game_tick:tick(4.0)
  lu.assertEquals(onscreen.text, "")
end

function TestAnnouncer:test_leaving_playing_clears_flash_message()
  local ctx = make_context(self)
  local onscreen = host.eui.nodes["announce/onscreen"]

  ctx.wave_director.wave_started:invoke({ number = 1, front = "South", starts_in = 0 })
  ctx.tree:flush()
  lu.assertNotEquals(onscreen.text, "")

  ctx.game_state.mode:set("Pregame")
  ctx.tree:flush()
  lu.assertEquals(onscreen.text, "")
end

function TestAnnouncer:test_cleans_up_nodes_on_detach()
  local ctx = make_context(self)

  self.tree:dispose()
  self.tree = nil

  lu.assertNil(host.eui.nodes["announce/onscreen"])
  lu.assertNil(host.eui.nodes["announce/warning/north"])
  lu.assertNil(host.eui.nodes["announce/warning/south"])
end
