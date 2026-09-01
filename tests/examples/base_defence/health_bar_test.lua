-- HealthBar 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local State = spoke.State
local SpokeTree = spoke.SpokeTree
local host = require("examples.base_defence.host_mock")
local HealthBar = require("examples.base_defence.health_bar")

TestHealthBar = {}

function TestHealthBar:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

function TestHealthBar:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

local function make_bar(self, opts)
  opts = opts or {}
  local fraction = opts.fraction or State.new(1)
  local is_alive = opts.is_alive or State.new(true)
  local bar = HealthBar.new({
    host = host,
    path = opts.path or "unit/health",
    fraction = fraction,
    is_alive = is_alive,
    hide_when_empty = opts.hide_when_empty,
  })
  self.tree = SpokeTree.spawn(bar)
  return bar, fraction, is_alive
end

function TestHealthBar:test_hidden_when_full()
  local _, fraction = make_bar(self)
  local node = host.eui.nodes["unit/health"]

  lu.assertFalse(node.visible)
  lu.assertEquals(node.fill, 1)

  fraction:set(1)
  lu.assertFalse(node.visible)
end

function TestHealthBar:test_syncs_fill_text_and_threshold_colours()
  local _, fraction = make_bar(self)
  local node = host.eui.nodes["unit/health"]

  fraction:set(0.75)
  lu.assertTrue(node.visible)
  lu.assertAlmostEquals(node.fill, 0.75, 1e-9)
  lu.assertEquals(node.text, "75%")
  lu.assertEquals(node.color, { r = 0, g = 1, b = 0, a = 1 })

  fraction:set(0.5)
  lu.assertEquals(node.fill, 0.5)
  lu.assertEquals(node.text, "50%")
  lu.assertEquals(node.color, { r = 1, g = 1, b = 0, a = 1 })

  fraction:set(0.2)
  lu.assertEquals(node.fill, 0.2)
  lu.assertEquals(node.text, "20%")
  lu.assertEquals(node.color, { r = 1, g = 0, b = 0, a = 1 })
end

function TestHealthBar:test_dead_health_hides_bar()
  local _, fraction, is_alive = make_bar(self)
  local node = host.eui.nodes["unit/health"]

  fraction:set(0.25)
  lu.assertTrue(node.visible)

  is_alive:set(false)
  lu.assertFalse(node.visible)
end

function TestHealthBar:test_hide_when_empty_optional()
  local _, fraction = make_bar(self, { hide_when_empty = true })
  local node = host.eui.nodes["unit/health"]

  fraction:set(0.5)
  lu.assertTrue(node.visible)

  fraction:set(0)
  lu.assertFalse(node.visible)
end

function TestHealthBar:test_clamps_fraction()
  local _, fraction = make_bar(self)
  local node = host.eui.nodes["unit/health"]

  fraction:set(1.5)
  lu.assertFalse(node.visible)
  lu.assertEquals(node.fill, 1)

  fraction:set(-0.25)
  lu.assertTrue(node.visible)
  lu.assertEquals(node.fill, 0)
  lu.assertEquals(node.text, "0%")
  lu.assertEquals(node.color, { r = 1, g = 0, b = 0, a = 1 })
end

function TestHealthBar:test_cleans_up_node_on_detach()
  local bar = make_bar(self)
  lu.assertNotNil(host.eui.nodes["unit/health"])

  self.tree:dispose()
  self.tree = nil

  lu.assertNil(host.eui.nodes["unit/health"])
  lu.assertNil(bar.node)
end
