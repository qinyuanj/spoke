-- status_ui 状态显示测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local State = spoke.State
local Trigger = spoke.Trigger
local SpokeTree = spoke.SpokeTree
local StatusUI = require("examples.base_defence.status_ui")

TestStatusUI = {}

function TestStatusUI:setUp()
  self.host = require("examples.base_defence.host_mock")
  self.host.eui.nodes = {}
  self.host.eui.order = {}
  self.host.eui.write_count = 0
end

function TestStatusUI:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  self.host.eui.nodes = {}
  self.host.eui.order = {}
  self.host.eui.write_count = 0
end

local function make_fakes()
  local game_state = {
    mode = State.new("Pregame"),
    money = State.new(100),
    collect_rate = State.new(0),
    core = {
      health = {
        hp_fraction = State.new(1),
      },
    },
  }
  local wave_director = {
    wave = State.new({ number = 1, front = "None", starts_in = 8 }),
    wave_started = Trigger.new(),
    wave_defeated = Trigger.new(),
  }
  return game_state, wave_director
end

function TestStatusUI:test_creates_all_hud_nodes()
  local gs, wd = make_fakes()
  local ui = StatusUI.new({ host = self.host, game_state = gs, wave_director = wd })
  self.tree = SpokeTree.spawn(ui)

  lu.assertNotNil(self.host.eui.nodes["hud/mode"])
  lu.assertNotNil(self.host.eui.nodes["hud/money"])
  lu.assertNotNil(self.host.eui.nodes["hud/collect_rate"])
  lu.assertNotNil(self.host.eui.nodes["hud/wave"])
  lu.assertNotNil(self.host.eui.nodes["hud/core"])
end

function TestStatusUI:test_initial_text_reflects_signals()
  local gs, wd = make_fakes()
  local ui = StatusUI.new({ host = self.host, game_state = gs, wave_director = wd })
  self.tree = SpokeTree.spawn(ui)

  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Pregame")
  lu.assertEquals(self.host.eui.nodes["hud/money"].text, "Money: $100 (+0/s)")
  lu.assertEquals(self.host.eui.nodes["hud/collect_rate"].text, "Collect: $0/s")
  lu.assertEquals(self.host.eui.nodes["hud/wave"].text, "Wave 1: in 8s")
  lu.assertEquals(self.host.eui.nodes["hud/core"].text, "Core: 100%")
end

function TestStatusUI:test_updates_when_signals_change()
  local gs, wd = make_fakes()
  local ui = StatusUI.new({ host = self.host, game_state = gs, wave_director = wd })
  self.tree = SpokeTree.spawn(ui)

  gs.mode:set("Playing")
  gs.money:set(80)
  gs.collect_rate:set(5)
  gs.core.health.hp_fraction:set(0.5)
  wd.wave:set({ number = 2, front = "South", starts_in = 3 })

  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Playing")
  lu.assertEquals(self.host.eui.nodes["hud/money"].text, "Money: $80 (+5/s)")
  lu.assertEquals(self.host.eui.nodes["hud/collect_rate"].text, "Collect: $5/s")
  lu.assertEquals(self.host.eui.nodes["hud/wave"].text, "Wave 2: South in 3s")
  lu.assertEquals(self.host.eui.nodes["hud/core"].text, "Core: 50%")
end

function TestStatusUI:test_wave_assaulting_format()
  local gs, wd = make_fakes()
  local ui = StatusUI.new({ host = self.host, game_state = gs, wave_director = wd })
  self.tree = SpokeTree.spawn(ui)

  wd.wave:set({ number = 1, front = "North", starts_in = 0 })

  lu.assertEquals(self.host.eui.nodes["hud/wave"].text, "Wave 1: North attacking")
end

function TestStatusUI:test_wave_front_revealed_format()
  local gs, wd = make_fakes()
  local ui = StatusUI.new({ host = self.host, game_state = gs, wave_director = wd })
  self.tree = SpokeTree.spawn(ui)

  wd.wave:set({ number = 3, front = "East", starts_in = 5 })

  lu.assertEquals(self.host.eui.nodes["hud/wave"].text, "Wave 3: East in 5s")
end

function TestStatusUI:test_cleans_up_nodes_on_detach()
  local gs, wd = make_fakes()
  local ui = StatusUI.new({ host = self.host, game_state = gs, wave_director = wd })
  self.tree = SpokeTree.spawn(ui)

  self.tree:dispose()

  lu.assertNil(self.host.eui.nodes["hud/mode"])
  lu.assertNil(self.host.eui.nodes["hud/money"])
  lu.assertNil(self.host.eui.nodes["hud/collect_rate"])
  lu.assertNil(self.host.eui.nodes["hud/wave"])
  lu.assertNil(self.host.eui.nodes["hud/core"])
  lu.assertEquals(#self.host.eui.order, 0)
end
