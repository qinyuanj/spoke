-- BuildingSpecs 测试：验证四建筑 spec 能被 Pool 正确 spawn，且建筑死亡后
-- 触发 Pool 回收（pool_instance 已回填）。
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local GameTick = require("examples.base_defence.game_tick")
local host = require("examples.base_defence.host_mock")
local GameState = require("examples.base_defence.game_state")
local Pool = require("examples.base_defence.pool")
local BuildingSpecs = require("examples.base_defence.building_specs")
local fixtures = require("tests.examples.base_defence.fixtures")

TestBuildingSpecs = {}

function TestBuildingSpecs:setUp()
  fixtures.reset_host()
end

function TestBuildingSpecs:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  fixtures.reset_host()
end

local function make_context(self)
  local game_tick = GameTick.new(0.05)
  local game_state = GameState.new({
    host = host,
    game_tick = game_tick,
    core = "external",
  })
  local pool = Pool.new({ host = host })

  local root = spoke.Epoch.extend("BuildingSpecsTestRoot", {
    init = function(_, s)
      s:call(game_state)
      s:call(pool)
    end,
  }).new()
  local tree = SpokeTree.spawn_manual(root)
  tree:flush()
  self.tree = tree

  local specs = BuildingSpecs.create({
    host = host,
    game_state = game_state,
    game_tick = game_tick,
    pool = pool,
  })

  return {
    pool = pool,
    specs = specs,
    game_tick = game_tick,
    game_state = game_state,
  }
end

function TestBuildingSpecs:test_specs_table_has_four_buildings()
  local ctx = make_context(self)
  lu.assertNotNil(ctx.specs.relay)
  lu.assertNotNil(ctx.specs.radar)
  lu.assertNotNil(ctx.specs.turret)
  lu.assertNotNil(ctx.specs.repair)
  for _, name in ipairs({ "relay", "radar", "turret", "repair" }) do
    local spec = ctx.specs[name]
    lu.assertEquals(type(spec.key), "string")
    lu.assertEquals(type(spec.prefab), "string")
    lu.assertEquals(type(spec.create), "function")
    lu.assertEquals(type(spec.cost), "number")
    lu.assertEquals(type(spec.radius), "number")
  end
end

function TestBuildingSpecs:test_spawn_relay_creates_power_node()
  local ctx = make_context(self)
  local inst = ctx.pool:spawn(ctx.specs.relay, { x = 2, y = 0, z = 0 })
  inst.epoch.building.pool_instance = inst

  lu.assertEquals(inst.entity.prefab, "relay")
  lu.assertTrue(inst.entity:is_active())
  lu.assertNotNil(inst.epoch.power_node)
  lu.assertNotNil(inst.epoch.has_power)
end

function TestBuildingSpecs:test_spawn_radar_creates_rotating_dish()
  local ctx = make_context(self)
  local inst = ctx.pool:spawn(ctx.specs.radar, { x = 2, y = 0, z = 0 })
  inst.epoch.building.pool_instance = inst

  lu.assertEquals(inst.entity.prefab, "radar")
  lu.assertNotNil(inst.epoch.radar_zone)
  lu.assertNotNil(inst.epoch.hover_info)
end

function TestBuildingSpecs:test_spawn_turret_creates_combat_building()
  local ctx = make_context(self)
  local inst = ctx.pool:spawn(ctx.specs.turret, { x = 2, y = 0, z = 0 })
  inst.epoch.building.pool_instance = inst

  lu.assertEquals(inst.entity.prefab, "turret")
  lu.assertNotNil(inst.epoch.enemy_zone)
  lu.assertNotNil(inst.epoch.turret_zone)
  lu.assertNotNil(inst.epoch.beam_node)
end

function TestBuildingSpecs:test_spawn_repair_creates_repair_building()
  local ctx = make_context(self)
  local inst = ctx.pool:spawn(ctx.specs.repair, { x = 2, y = 0, z = 0 })
  inst.epoch.building.pool_instance = inst

  lu.assertEquals(inst.entity.prefab, "repair")
  lu.assertNotNil(inst.epoch.repair_zone)
  lu.assertNotNil(inst.epoch.patient)
end

function TestBuildingSpecs:test_building_death_recycles_via_pool()
  local ctx = make_context(self)
  local inst = ctx.pool:spawn(ctx.specs.relay, { x = 2, y = 0, z = 0 })
  inst.epoch.building.pool_instance = inst
  local entity_id = inst.entity.id

  inst.epoch.health:damage(1000)
  ctx.game_tick:tick(0.05)
  self.tree:flush()

  lu.assertFalse(inst.entity:is_active())
  lu.assertEquals(ctx.pool:idle_count("relay"), 1)

  -- 复用时仍是同一实体。
  local inst2 = ctx.pool:spawn(ctx.specs.relay, { x = 4, y = 0, z = 4 })
  inst2.epoch.building.pool_instance = inst2
  lu.assertEquals(inst2.entity.id, entity_id)
  lu.assertTrue(inst2.entity:is_active())
end

function TestBuildingSpecs:test_overrides_apply()
  local ctx = make_context(self)
  local specs = BuildingSpecs.create({
    host = host,
    game_state = ctx.game_state,
    game_tick = ctx.game_tick,
    pool = ctx.pool,
    overrides = {
      turret = {
        cost = 123,
        building = {
          max_hp = 999,
          range = 42,
        },
      },
    },
  })
  lu.assertEquals(specs.turret.cost, 123)
  local inst = ctx.pool:spawn(specs.turret, { x = 2, y = 0, z = 0 })
  lu.assertEquals(inst.epoch.building.health.max_hp:now(), 999)
  lu.assertEquals(inst.epoch.range, 42)
end
