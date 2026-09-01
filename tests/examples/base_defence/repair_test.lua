-- Repair 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime")
local host = require("examples.base_defence.host_mock")
local CollisionWorld = require("examples.base_defence.collision")
local GameTick = require("examples.base_defence.game_tick")

-- 避免其他测试的模块缓存污染本模块的静态状态（Building._all 等）。
package.loaded["examples.base_defence.repair"] = nil
package.loaded["examples.base_defence.building"] = nil
package.loaded["examples.base_defence.health"] = nil
package.loaded["examples.base_defence.power_node"] = nil

local Repair = require("examples.base_defence.repair")
local Building = require("examples.base_defence.building")
local PowerNode = require("examples.base_defence.power_node")

TestRepair = {}

function TestRepair:setUp()
  SpokeRuntime._reset_for_tests()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
  self.trees = {}
end

function TestRepair:tearDown()
  for _, tree in ipairs(self.trees) do
    tree:dispose()
  end
  self.trees = {}
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
end

local function make_root(power_zone, game_tick, position)
  local root = PowerNode.new({
    is_root = true,
    provide_range = 4,
    position = position or { x = 0, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })
  local tree = SpokeTree.spawn(root)
  return root, tree
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.05)
  local power_zone = opts.power_zone or CollisionWorld.new()
  local ground_zone = opts.ground_zone or CollisionWorld.new()
  local repair_zone = opts.repair_zone or CollisionWorld.new()

  -- 碰撞世界由 game_tick 驱动，保证 sensor overlaps 与电力连接同步刷新。
  game_tick:listen(function(_)
    power_zone:tick()
    ground_zone:tick()
    repair_zone:tick()
  end)

  local root, root_tree = make_root(power_zone, game_tick, opts.root_position)
  local entity = host.entity.spawn("repair", opts.position or { x = 0, y = 0, z = 0 })
  local repair = Repair.new({
    host = host,
    entity = entity,
    max_hp = opts.max_hp or 10,
    display_name = opts.display_name or "Repair",
    range = opts.range or 5,
    repair_rate = opts.repair_rate or 0.5,
    power_zone = power_zone,
    repair_zone = repair_zone,
    ground_zone = ground_zone,
    game_tick = game_tick,
  })
  local repair_tree = SpokeTree.spawn(repair)

  table.insert(self.trees, root_tree)
  table.insert(self.trees, repair_tree)

  return {
    root = root,
    game_tick = game_tick,
    entity = entity,
    repair = repair,
    power_zone = power_zone,
    ground_zone = ground_zone,
    repair_zone = repair_zone,
  }
end

local function add_casualty(ctx, position, max_hp, damage)
  local entity = host.entity.spawn("casualty", position)
  local b = Building.new({
    host = host,
    entity = entity,
    max_hp = max_hp or 10,
    display_name = "Casualty",
    ground_zone = ctx.ground_zone,
    game_tick = ctx.game_tick,
  })
  local tree = SpokeTree.spawn(b)
  if damage and damage > 0 then
    b.health:damage(damage)
  end
  return b
end

local function advance(ctx, seconds, step)
  ctx.game_tick:advance(seconds, step)
end

local function beam_node(ctx)
  return host.eui.nodes["repair_" .. ctx.entity.id .. "_beam"]
end

function TestRepair:test_hover_info_coverage_is_repair()
  local ctx = make_context(self)
  local info = ctx.repair.hover_info:now()

  lu.assertEquals(info.coverage, "Repair")
  lu.assertStrContains(info.description, "REPAIR")
  lu.assertStrContains(info.description, "most damaged")
  lu.assertIs(info.power_node, ctx.repair.power_node)
end

function TestRepair:test_repair_zone_collider_registered_and_removed_on_death()
  local ctx = make_context(self, { range = 5 })
  advance(ctx, 0.2)

  local hits = ctx.repair_zone:query({ center = ctx.entity:get_position(), radius = 1 })
  lu.assertEquals(#hits, 1)
  lu.assertEquals(hits[1].owner, ctx.repair)

  ctx.repair.building.health:damage(10)
  advance(ctx, 0.1)

  hits = ctx.repair_zone:query({ center = ctx.entity:get_position(), radius = 1 })
  lu.assertEquals(#hits, 0)
end

function TestRepair:test_selects_most_damaged_and_heals()
  local ctx = make_context(self, { range = 5, repair_rate = 0.5, step = 0.05 })
  advance(ctx, 0.2) -- 电力 debounce 稳定

  local a = add_casualty(ctx, { x = 2, y = 0, z = 0 }, 10, 7) -- 30% HP
  local b = add_casualty(ctx, { x = -2, y = 0, z = 0 }, 10, 5) -- 50% HP
  advance(ctx, 0.1)

  local beam = beam_node(ctx)
  lu.assertTrue(beam.visible)
  lu.assertIs(ctx.repair.patient:now(), a)
  lu.assertEquals(beam.shape.to, a.entity:get_position())

  local frac_before = a.health.hp_fraction:now()
  advance(ctx, 2.0)

  lu.assertAlmostEquals(a.health.hp_fraction:now(), frac_before + 0.1, 0.05)
  lu.assertAlmostEquals(b.health.hp_fraction:now(), 0.5, 0.01)
end

function TestRepair:test_releases_full_patient_and_switches_to_next()
  local ctx = make_context(self, { range = 5, repair_rate = 5, step = 0.05 })
  advance(ctx, 0.2)

  local a = add_casualty(ctx, { x = 2, y = 0, z = 0 }, 10, 5) -- 50% HP
  local b = add_casualty(ctx, { x = -2, y = 0, z = 0 }, 10, 3) -- 70% HP
  advance(ctx, 0.1)
  lu.assertIs(ctx.repair.patient:now(), a)

  -- 以 5 HP/s 修复，1 秒刚好把 A 修满。
  advance(ctx, 1.0)
  lu.assertAlmostEquals(a.health.hp_fraction:now(), 1, 1e-9)

  -- A 满血后应释放并转修 B。
  advance(ctx, 0.2)
  lu.assertIs(ctx.repair.patient:now(), b)
  lu.assertTrue(b.health.hp_fraction:now() > 0.7)
end

function TestRepair:test_does_not_repair_self()
  local ctx = make_context(self, { range = 5, repair_rate = 5, step = 0.05 })
  advance(ctx, 0.2)

  ctx.repair.building.health:damage(5)
  advance(ctx, 0.5)

  local beam = beam_node(ctx)
  lu.assertFalse(beam.visible)
  lu.assertNil(ctx.repair.patient:now())
  lu.assertAlmostEquals(ctx.repair.health.hp_fraction:now(), 0.5, 0.01)
end

function TestRepair:test_power_loss_stops_healing()
  local ctx = make_context(self, { range = 5, repair_rate = 5, step = 0.05 })
  advance(ctx, 0.2)

  local a = add_casualty(ctx, { x = 2, y = 0, z = 0 }, 10, 5)
  advance(ctx, 0.1)

  local beam = beam_node(ctx)
  lu.assertTrue(beam.visible)
  local frac_before = a.health.hp_fraction:now()

  -- 断电：禁用根节点，下游经 debounce 后失电。
  ctx.root.is_enabled:set(false)
  advance(ctx, 0.2)

  lu.assertFalse(beam.visible)
  lu.assertNil(ctx.repair.patient:now())

  -- debounce 期间可能已修了一小段时间；以失电稳定后的血量为准。
  local frac_after_outage = a.health.hp_fraction:now()
  advance(ctx, 1.0)
  lu.assertAlmostEquals(a.health.hp_fraction:now(), frac_after_outage, 0.01)
end

function TestRepair:test_reselects_after_patient_dies()
  local ctx = make_context(self, { range = 5, repair_rate = 5, step = 0.05 })
  advance(ctx, 0.2)

  local a = add_casualty(ctx, { x = 2, y = 0, z = 0 }, 10, 5)
  local b = add_casualty(ctx, { x = -2, y = 0, z = 0 }, 10, 3)
  advance(ctx, 0.1)
  lu.assertIs(ctx.repair.patient:now(), a)

  a.health:damage(10)
  advance(ctx, 0.2)

  lu.assertIs(ctx.repair.patient:now(), b)
  local beam = beam_node(ctx)
  lu.assertEquals(beam.shape.to, b.entity:get_position())
end

function TestRepair:test_reselects_after_patient_leaves_range()
  local ctx = make_context(self, { range = 5, repair_rate = 5, step = 0.05 })
  advance(ctx, 0.2)

  local a = add_casualty(ctx, { x = 2, y = 0, z = 0 }, 10, 5)
  local b = add_casualty(ctx, { x = -2, y = 0, z = 0 }, 10, 3)
  advance(ctx, 0.1)
  lu.assertIs(ctx.repair.patient:now(), a)

  a.entity:set_position({ x = 10, y = 0, z = 0 })
  advance(ctx, 0.2)

  lu.assertIs(ctx.repair.patient:now(), b)
end
