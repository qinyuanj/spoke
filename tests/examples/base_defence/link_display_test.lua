-- LinkDisplay 模块测试：全电网链段与单链渲染
local lu = require("luaunit")
local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local Effect = spoke.Effect
local State = spoke.State
local SpokeTree = spoke.SpokeTree
local host = require("examples.base_defence.host_mock")
local LinkDisplay = require("examples.base_defence.link_display")
local PowerNode = require("examples.base_defence.power_node")

TestLinkDisplay = {}

function TestLinkDisplay:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  PowerNode.all:set({})
end

function TestLinkDisplay:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  PowerNode.all:set({})
end

local function make_node(serial, x, z)
  local node = {
    _serial = serial,
    _position = { x = x, y = 0, z = z },
    parent = State.new(nil),
  }
  function node:position()
    return self._position
  end
  return node
end

function TestLinkDisplay:test_draw_all_renders_every_parent_edge()
  local root = make_node(1, 0, 0)
  local relay = make_node(2, 2, 0)
  local leaf = make_node(3, 4, 0)
  relay.parent:set(root)
  leaf.parent:set(relay)
  PowerNode.all:set({ root, relay, leaf })

  local epoch = Epoch.extend("LinkAllRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        LinkDisplay.draw_all(ss, {
          host = host,
          path = "overlay/links",
          colour = { r = 0, g = 1, b = 1, a = 1 },
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn(epoch.new({}))
  local lines = {}
  for _, path in ipairs(host.eui.order) do
    local node = host.eui.nodes[path]
    if node.shape and node.shape.type == "line" then
      lines[#lines + 1] = node
    end
  end
  lu.assertEquals(#lines, 2)
  table.sort(lines, function(a, b) return a.shape.from.x < b.shape.from.x end)
  lu.assertEquals(lines[1].shape.from, { x = 2, y = 0, z = 0 })
  lu.assertEquals(lines[1].shape.to, { x = 0, y = 0, z = 0 })
  lu.assertEquals(lines[2].shape.from, { x = 4, y = 0, z = 0 })
  lu.assertEquals(lines[2].shape.to, { x = 2, y = 0, z = 0 })
end

function TestLinkDisplay:test_draw_all_updates_when_parent_changes()
  local root = make_node(1, 0, 0)
  local relay = make_node(2, 2, 0)
  local leaf = make_node(3, 4, 0)
  relay.parent:set(root)
  leaf.parent:set(relay)
  PowerNode.all:set({ root, relay, leaf })

  local epoch = Epoch.extend("LinkAllUpdateRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        LinkDisplay.draw_all(ss, {
          host = host,
          path = "overlay/links",
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn(epoch.new({}))

  -- 改接后，leaf 的链段终点应变成 root。
  leaf.parent:set(root)
  local found = {}
  for _, path in ipairs(host.eui.order) do
    local node = host.eui.nodes[path]
    if node.shape and node.shape.type == "line" and node.shape.from.x == 4 then
      found[#found + 1] = node
    end
  end
  lu.assertEquals(#found, 1)
  lu.assertEquals(found[1].shape.to, { x = 0, y = 0, z = 0 })
end

function TestLinkDisplay:test_draw_chain_walks_to_root()
  local root = make_node(1, 0, 0)
  local relay = make_node(2, 2, 0)
  local leaf = make_node(3, 4, 0)
  relay.parent:set(root)
  leaf.parent:set(relay)

  local epoch = Epoch.extend("LinkChainRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        LinkDisplay.draw_chain(ss, {
          host = host,
          path = "overlay/chain",
          start = leaf,
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn(epoch.new({}))
  local lines = {}
  for _, path in ipairs(host.eui.order) do
    local node = host.eui.nodes[path]
    if node.shape and node.shape.type == "line" then
      lines[#lines + 1] = node
    end
  end
  lu.assertEquals(#lines, 2)
  lu.assertEquals(lines[1].shape.from, { x = 4, y = 0, z = 0 })
  lu.assertEquals(lines[1].shape.to, { x = 2, y = 0, z = 0 })
  lu.assertEquals(lines[2].shape.from, { x = 2, y = 0, z = 0 })
  lu.assertEquals(lines[2].shape.to, { x = 0, y = 0, z = 0 })
end

function TestLinkDisplay:test_cleanup_destroys_rendered_lines()
  local root = make_node(1, 0, 0)
  local relay = make_node(2, 2, 0)
  relay.parent:set(root)
  PowerNode.all:set({ root, relay })

  local epoch = Epoch.extend("LinkCleanupRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        LinkDisplay.draw_all(ss, {
          host = host,
          path = "overlay/cleanup",
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn(epoch.new({}))
  lu.assertNotNil(host.eui.nodes["overlay/cleanup_2_1"])

  self.tree:dispose()
  self.tree = nil
  lu.assertNil(host.eui.nodes["overlay/cleanup_2_1"])
end
