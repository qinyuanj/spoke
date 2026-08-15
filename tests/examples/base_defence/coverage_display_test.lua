-- CoverageDisplay 模块测试：zone 覆盖圈与单圆渲染
local lu = require("luaunit")
local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local Effect = spoke.Effect
local State = spoke.State
local SpokeTree = spoke.SpokeTree
local host = require("examples.base_defence.host_mock")
local CollisionWorld = require("examples.base_defence.collision")
local CoverageDisplay = require("examples.base_defence.coverage_display")

TestCoverageDisplay = {}

function TestCoverageDisplay:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

function TestCoverageDisplay:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
end

function TestCoverageDisplay:test_draw_zone_renders_overlapping_colliders_as_rings()
  local zone = CollisionWorld.new(4)
  local pos = { x = 2, y = 0, z = 0 }
  local root = Epoch.extend("CoverageZoneRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        ss:use(zone:add_collider({ name = "tower" }, function()
          return { center = pos, radius = 3 }
        end))
        CoverageDisplay.draw_zone(ss, {
          host = host,
          zone = zone,
          path = "overlay/coverage",
          area = function()
            return { center = { x = 0, y = 0, z = 0 }, radius = 10 }
          end,
          colour = { r = 1, g = 0.5, b = 0, a = 1 },
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn_manual(root.new({}))
  self.tree:flush()
  zone:tick()
  self.tree:flush()

  local node = host.eui.nodes["overlay/coverage_1"]
  lu.assertNotNil(node)
  lu.assertTrue(node.visible)
  lu.assertEquals(node.shape.type, "ring")
  lu.assertEquals(node.shape.center.x, 2)
  lu.assertEquals(node.shape.radius, 3)
  lu.assertEquals(node.color, { r = 1, g = 0.5, b = 0, a = 1 })
end

function TestCoverageDisplay:test_draw_zone_filter_keeps_matching_owners_only()
  local zone = CollisionWorld.new(4)
  local root = Epoch.extend("CoverageFilterRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        ss:use(zone:add_collider({ provider = true }, function()
          return { center = { x = 1, y = 0, z = 0 }, radius = 2 }
        end))
        ss:use(zone:add_collider({ provider = false }, function()
          return { center = { x = -1, y = 0, z = 0 }, radius = 2 }
        end))
        CoverageDisplay.draw_zone(ss, {
          host = host,
          zone = zone,
          path = "overlay/providers",
          area = function()
            return { center = { x = 0, y = 0, z = 0 }, radius = 10 }
          end,
          filter = function(owner)
            return owner.provider == true
          end,
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn_manual(root.new({}))
  self.tree:flush()
  zone:tick()
  self.tree:flush()

  lu.assertNotNil(host.eui.nodes["overlay/providers_1"])
  lu.assertNil(host.eui.nodes["overlay/providers_2"])
end

function TestCoverageDisplay:test_draw_circle_follows_circle_signal()
  local circle = State.new({ center = { x = 3, y = 0, z = 4 }, radius = 1 })
  local colour = State.new({ r = 0, g = 1, b = 0, a = 1 })
  local root = Epoch.extend("CoverageCircleRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        CoverageDisplay.draw_circle(ss, {
          host = host,
          path = "overlay/footprint",
          circle = circle,
          colour = colour,
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn(root.new({}))
  local node = host.eui.nodes["overlay/footprint"]
  lu.assertTrue(node.visible)
  lu.assertEquals(node.shape.type, "ring")
  lu.assertEquals(node.shape.center.x, 3)
  lu.assertEquals(node.shape.center.z, 4)
  lu.assertEquals(node.shape.radius, 1)
  lu.assertEquals(node.color, { r = 0, g = 1, b = 0, a = 1 })

  circle:set({ center = { x = -2, y = 0, z = 1 }, radius = 2 })
  colour:set({ r = 1, g = 0, b = 0, a = 1 })
  lu.assertEquals(node.shape.center.x, -2)
  lu.assertEquals(node.shape.radius, 2)
  lu.assertEquals(node.color, { r = 1, g = 0, b = 0, a = 1 })
end

function TestCoverageDisplay:test_cleanup_destroys_rendered_nodes()
  local zone = CollisionWorld.new(4)
  local root = Epoch.extend("CoverageCleanupRoot", {
    init = function(self, s)
      s:call(Effect.new("Composition", function(ss)
        ss:use(zone:add_collider({}, function()
          return { center = { x = 0, y = 0, z = 0 }, radius = 1 }
        end))
        CoverageDisplay.draw_zone(ss, {
          host = host,
          zone = zone,
          path = "overlay/cleanup",
          area = function()
            return { center = { x = 0, y = 0, z = 0 }, radius = 10 }
          end,
        })
      end))
    end,
  })

  self.tree = SpokeTree.spawn_manual(root.new({}))
  self.tree:flush()
  zone:tick()
  self.tree:flush()
  lu.assertNotNil(host.eui.nodes["overlay/cleanup_1"])

  self.tree:dispose()
  self.tree = nil
  lu.assertNil(host.eui.nodes["overlay/cleanup_1"])
end
