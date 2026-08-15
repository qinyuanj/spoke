-- SideBar 模块测试：四面板路由 + 反应式文本
local lu = require("luaunit")
local spoke = require("src.spoke")
local State = spoke.State
local SpokeTree = spoke.SpokeTree
local host = require("examples.base_defence.host_mock")
local SideBar = require("examples.base_defence.sidebar")

TestSideBar = {}

function TestSideBar:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

function TestSideBar:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

local function make_fakes()
  local game_state = {
    mode = State.new("Pregame"),
    money = State.new(0),
    collect_rate = State.new(0),
    resources_remaining = State.new(0),
  }
  local wave_director = {
    wave = State.new({ number = 1, front = "None", starts_in = 8 }),
  }
  return game_state, wave_director
end

local function make_sidebar(self, opts)
  opts = opts or {}
  local gs, wd = make_fakes()
  local sidebar = SideBar.new({
    host = host,
    game_state = gs,
    wave_director = wd,
    interactions = opts.interactions,
  })
  self.tree = SpokeTree.spawn(sidebar)
  return sidebar, gs, wd
end

function TestSideBar:test_pregame_panel_starts_visible()
  make_sidebar(self)

  lu.assertTrue(host.eui.nodes["sidebar/pregame"].visible)
  lu.assertFalse(host.eui.nodes["sidebar/gameplay"].visible)
  lu.assertFalse(host.eui.nodes["sidebar/gameover"].visible)
  lu.assertFalse(host.eui.nodes["sidebar/victory"].visible)
end

function TestSideBar:test_routes_all_four_modes()
  local _, gs = make_sidebar(self)

  gs.mode:set("Playing")
  lu.assertTrue(host.eui.nodes["sidebar/gameplay"].visible)
  lu.assertFalse(host.eui.nodes["sidebar/pregame"].visible)

  gs.mode:set("GameOver")
  lu.assertTrue(host.eui.nodes["sidebar/gameover"].visible)
  lu.assertFalse(host.eui.nodes["sidebar/gameplay"].visible)

  gs.mode:set("Victory")
  lu.assertTrue(host.eui.nodes["sidebar/victory"].visible)
  lu.assertFalse(host.eui.nodes["sidebar/gameover"].visible)

  gs.mode:set("Pregame")
  lu.assertTrue(host.eui.nodes["sidebar/pregame"].visible)
  lu.assertFalse(host.eui.nodes["sidebar/victory"].visible)
end

function TestSideBar:test_gameplay_reactive_texts()
  local _, gs, wd = make_sidebar(self)

  gs.mode:set("Playing")
  gs.money:set(100)
  gs.collect_rate:set(5)
  gs.resources_remaining:set(3)
  wd.wave:set({ number = 2, front = "South", starts_in = 4 })

  lu.assertEquals(host.eui.nodes["sidebar/gameplay/money"].text, "Money: $100 (+5/s)")
  lu.assertEquals(host.eui.nodes["sidebar/gameplay/wave"].text, "Wave 2: South in 4s")
  lu.assertEquals(host.eui.nodes["sidebar/gameplay/resources"].text, "Resource Sites: 3")
  lu.assertTrue(host.eui.nodes["sidebar/gameplay/money"].visible)
  lu.assertTrue(host.eui.nodes["sidebar/gameplay/wave"].visible)
end

function TestSideBar:test_money_shows_harvesting_paused_during_assault()
  local _, gs, wd = make_sidebar(self)

  gs.mode:set("Playing")
  gs.money:set(80)
  gs.collect_rate:set(2)
  wd.wave:set({ number = 1, front = "North", starts_in = 0 })

  lu.assertEquals(host.eui.nodes["sidebar/gameplay/money"].text,
    "Money: $80 (+2/s)\nharvesting paused")
end

function TestSideBar:test_wave_text_formats()
  local _, gs, wd = make_sidebar(self)
  gs.mode:set("Playing")

  wd.wave:set({ number = 3, front = "East", starts_in = 5 })
  lu.assertEquals(host.eui.nodes["sidebar/gameplay/wave"].text, "Wave 3: East in 5s")

  wd.wave:set({ number = 3, front = "East", starts_in = 0 })
  lu.assertEquals(host.eui.nodes["sidebar/gameplay/wave"].text, "Wave 3: East attacking")

  wd.wave:set({ number = 4, front = "None", starts_in = 9 })
  lu.assertEquals(host.eui.nodes["sidebar/gameplay/wave"].text, "Wave 4: in 9s")
end

function TestSideBar:test_message_line_priority()
  local interactions = {
    placing = State.new(nil),
    hovering = State.new(nil),
  }
  local _, gs = make_sidebar(self, { interactions = interactions })
  gs.mode:set("Playing")

  local message = host.eui.nodes["sidebar/gameplay/message"]
  lu.assertEquals(message.text, "")

  interactions.placing:set({ display_name = "Turret" })
  lu.assertEquals(message.text, "Placing Turret — press Escape to cancel")

  local hovered = { hover_info = State.new({ description = "RADAR\\n\\nReveals enemies." }) }
  interactions.placing:set(nil)
  interactions.hovering:set(hovered)
  lu.assertEquals(message.text, "RADAR\\n\\nReveals enemies.")

  interactions.hovering:set(nil)
  lu.assertEquals(message.text, "")
end

function TestSideBar:test_cleans_up_nodes_on_detach()
  local sidebar = make_sidebar(self)

  lu.assertNotNil(host.eui.nodes["sidebar/pregame"])

  self.tree:dispose()
  self.tree = nil

  lu.assertNil(host.eui.nodes["sidebar/pregame"])
  lu.assertNil(host.eui.nodes["sidebar/gameplay"])
  lu.assertNil(host.eui.nodes["sidebar/gameplay/money"])
  lu.assertNil(sidebar.panels)
end
