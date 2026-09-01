-- Building 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local State = spoke.State
local host = require("examples.base_defence.host_mock")
local Building = require("examples.base_defence.building")
local GameTick = require("examples.base_defence.game_tick")
local CollisionWorld = require("examples.base_defence.collision")
local Pool = require("examples.base_defence.pool")

TestBuilding = {}

function TestBuilding:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
  Building._all = {}
end

function TestBuilding:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  Building._all = {}
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.05)
  local entity = host.entity.spawn("building", opts.position or { x = 0, y = 0, z = 0 })
  local power_state
  if opts.power_state then
    power_state = opts.power_state
  elseif opts.power ~= false then
    power_state = State.new(true)
  end
  local power = power_state and { has_power = power_state } or nil
  local building = Building.new({
    host = host,
    entity = entity,
    max_hp = opts.max_hp or 10,
    display_name = opts.display_name or "TestBuilding",
    radius = opts.radius or 1,
    ground_zone = opts.ground_zone,
    power = power,
    game_tick = game_tick,
  })
  local tree = SpokeTree.spawn(building)
  self.tree = tree
  return {
    tree = tree,
    game_tick = game_tick,
    entity = entity,
    building = building,
    power_state = power_state,
  }
end

function TestBuilding:test_hp_bar_hidden_at_full_visible_after_damage_destroyed_on_detach()
  local ctx = make_context(self)
  local path = "building_" .. ctx.entity.id .. "_hp"
  local node = host.eui.nodes[path]
  lu.assertNotNil(node)
  lu.assertFalse(node.visible)

  ctx.building.health:damage(3)

  lu.assertTrue(node.visible)
  lu.assertEquals(node.text, "70%")

  ctx.tree:dispose()
  self.tree = nil
  lu.assertNil(host.eui.nodes[path])
end

function TestBuilding:test_all_registry_adds_and_removes()
  local ctx = make_context(self)
  lu.assertEquals(Building.all(), { ctx.building })

  ctx.building.health:damage(10)

  lu.assertEquals(Building.all(), {})
end

function TestBuilding:test_all_registry_removes_on_detach()
  local ctx = make_context(self)
  lu.assertEquals(#Building.all(), 1)

  ctx.tree:dispose()
  self.tree = nil

  lu.assertEquals(Building.all(), {})
end

function TestBuilding:test_ground_zone_footprint_registered_and_removed()
  local zone = CollisionWorld.new()
  local ctx = make_context(self, {
    ground_zone = zone,
    position = { x = 5, y = 0, z = 5 },
    radius = 2,
  })

  zone:tick()
  local hits = zone:query({ center = { x = 5, y = 0, z = 5 }, radius = 1 })
  lu.assertEquals(#hits, 1)
  lu.assertEquals(hits[1].owner, ctx.building)

  ctx.building.health:damage(10)
  zone:tick()

  hits = zone:query({ center = { x = 5, y = 0, z = 5 }, radius = 1 })
  lu.assertEquals(#hits, 0)
end

function TestBuilding:test_damage_flash_red_then_recover_white()
  local ctx = make_context(self)

  ctx.building.health:damage(2)

  lu.assertEquals(ctx.entity:get_color(), { r = 1, g = 0, b = 0, a = 1 })

  ctx.game_tick:advance(0.1)

  lu.assertEquals(ctx.entity:get_color(), { r = 1, g = 1, b = 1, a = 1 })
end

function TestBuilding:test_power_loss_dims_and_restore_recovers()
  local power_state = State.new(true)
  local ctx = make_context(self, { power_state = power_state })

  lu.assertEquals(ctx.entity:get_color(), { r = 1, g = 1, b = 1, a = 1 })

  power_state:set(false)

  lu.assertEquals(ctx.entity:get_color(), { r = 0.35, g = 0.35, b = 0.35, a = 1 })

  power_state:set(true)

  lu.assertEquals(ctx.entity:get_color(), { r = 1, g = 1, b = 1, a = 1 })
end

function TestBuilding:test_death_without_pool_destroys_entity()
  local ctx = make_context(self)
  local id = ctx.entity.id
  lu.assertNotNil(host.entity.by_id[id])

  ctx.building.health:damage(10)

  lu.assertNil(host.entity.by_id[id])
end

function TestBuilding:test_death_with_pool_despawns_to_idle()
  local game_tick = GameTick.new(0.05)
  local pool = Pool.new({ host = host })
  local tree = SpokeTree.spawn_manual(pool)
  tree:flush()
  self.tree = tree

  local epoch_ref = {}
  local spec = {
    key = "bld",
    prefab = "bld",
    create = function(ctx)
      local b = Building.new({
        host = host,
        entity = ctx.entity,
        max_hp = 10,
        game_tick = game_tick,
        pool = pool,
      })
      epoch_ref.building = b
      return b
    end,
  }

  local inst = pool:spawn(spec, { x = 0, y = 0, z = 0 })
  epoch_ref.building.pool_instance = inst
  local entity_id = inst.entity.id
  lu.assertEquals(pool:idle_count("bld"), 0)
  lu.assertTrue(inst.entity:is_active())

  epoch_ref.building.health:damage(10)
  tree:flush()

  lu.assertFalse(inst.entity:is_active())
  lu.assertEquals(pool:idle_count("bld"), 1)
  lu.assertNotNil(host.entity.by_id[entity_id])
end

function TestBuilding:test_detach_resets_health_to_full()
  local ctx = make_context(self)
  ctx.building.health:damage(7)
  lu.assertAlmostEquals(ctx.building.health.hp_fraction:now(), 0.3, 1e-9)

  ctx.tree:dispose()
  self.tree = nil

  lu.assertAlmostEquals(ctx.building.health.hp_fraction:now(), 1, 1e-9)
  lu.assertTrue(ctx.building.health.is_alive:now())
end
