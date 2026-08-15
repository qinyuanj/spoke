-- Core 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local State = spoke.State
local host = require("examples.base_defence.host_mock")
local Core = require("examples.base_defence.core")
local CollisionWorld = require("examples.base_defence.collision")
local GameTick = require("examples.base_defence.game_tick")

TestCore = {}

function TestCore:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
end

function TestCore:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.05)
  local entity = host.entity.spawn("core", opts.position or { x = 0, y = 0, z = 0 })
  local core = Core.new({
    host = host,
    entity = entity,
    max_hp = opts.max_hp or 10,
    display_name = opts.display_name or "Core",
    provide_range = opts.provide_range or 4,
    power_zone = opts.power_zone,
    ground_zone = opts.ground_zone,
    game_tick = game_tick,
  })
  local tree = SpokeTree.spawn(core)
  self.tree = tree
  return {
    tree = tree,
    game_tick = game_tick,
    entity = entity,
    core = core,
  }
end

function TestCore:test_hover_info_content_and_coverage()
  local ctx = make_context(self)
  local info = ctx.core.hover_info:now()

  lu.assertStrContains(info.description, "CORE")
  lu.assertStrContains(info.description, "power grid")
  lu.assertStrContains(info.description, "destroyed")
  lu.assertEquals(info.coverage, "Power")
  lu.assertEquals(info.power_node, ctx.core)
end

function TestCore:test_power_zone_provider_collider_is_sensed()
  local zone = CollisionWorld.new()
  local ctx = make_context(self, {
    power_zone = zone,
    position = { x = 1, y = 0, z = 2 },
    provide_range = 5,
  })

  zone:tick()
  local sensor = zone:add_sensor(function()
    return { center = { x = 1, y = 0, z = 2 }, radius = 1 }
  end)
  zone:tick()

  local overlaps = sensor.overlaps:now()
  lu.assertEquals(#overlaps, 1)
  lu.assertTrue(overlaps[1].owner.is_provider)
  lu.assertEquals(overlaps[1].owner.node, ctx.core)
end

function TestCore:test_death_removes_provider_collider_and_health_tracks_damage()
  local zone = CollisionWorld.new()
  local ctx = make_context(self, {
    power_zone = zone,
    position = { x = 0, y = 0, z = 0 },
    provide_range = 3,
  })

  zone:tick()
  local sensor = zone:add_sensor(function()
    return { center = { x = 0, y = 0, z = 0 }, radius = 1 }
  end)
  zone:tick()
  lu.assertEquals(#sensor.overlaps:now(), 1)

  ctx.core.health:damage(5)
  lu.assertAlmostEquals(ctx.core.health.hp_fraction:now(), 0.5, 1e-9)

  ctx.core.health:damage(5)
  zone:tick()
  lu.assertEquals(#sensor.overlaps:now(), 0)
end

function TestCore:test_entity_and_health_delegated()
  local ctx = make_context(self)
  lu.assertEquals(ctx.core.entity, ctx.entity)
  lu.assertEquals(ctx.core.health, ctx.core.building.health)
end
