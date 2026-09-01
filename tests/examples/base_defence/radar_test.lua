-- Radar 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local host = require("examples.base_defence.host_mock")
local CollisionWorld = require("examples.base_defence.collision")
local GameTick = require("examples.base_defence.game_tick")
local PowerNode = require("examples.base_defence.power_node")

-- 其他测试可能注入 stub，这里重置缓存以加载真实实现。
package.loaded["examples.base_defence.health"] = nil
package.loaded["examples.base_defence.building"] = nil
package.loaded["examples.base_defence.radar"] = nil
local Radar = require("examples.base_defence.radar")

TestRadar = {}

local STEP = 0.05
local DEBOUNCE = 0.15

function TestRadar:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
end

function TestRadar:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  if self.root_tree then
    self.root_tree:dispose()
    self.root_tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
end

local function find_dish()
  for _, e in pairs(host.entity.by_id) do
    if e.prefab == "RadarDish" then
      return e
    end
  end
  return nil
end

local function make_context(self, opts)
  opts = opts or {}
  -- 确保每次拿到未被 stub 污染的 Radar。
  package.loaded["examples.base_defence.health"] = nil
  package.loaded["examples.base_defence.building"] = nil
  package.loaded["examples.base_defence.radar"] = nil
  local FreshRadar = require("examples.base_defence.radar")

  local game_tick = GameTick.new(opts.step or STEP)
  local power_zone = opts.power_zone or CollisionWorld.new()
  local radar_zone = opts.radar_zone or CollisionWorld.new()

  game_tick:listen(function(dt) power_zone:tick() end)
  game_tick:listen(function(dt) radar_zone:tick() end)

  -- 裸 root PowerNode 作为电网源。
  local root = PowerNode.new({
    is_root = true,
    provide_range = 4,
    position = opts.root_position or { x = 0, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })
  local root_tree = SpokeTree.spawn(root)
  self.root_tree = root_tree

  local entity = host.entity.spawn("RadarBuilding", opts.position or { x = 2, y = 0, z = 0 })
  entity:set_rotation(opts.rotation or 0)

  local radar = FreshRadar.new({
    host = host,
    entity = entity,
    max_hp = opts.max_hp or 10,
    display_name = opts.display_name or "Radar",
    range = opts.range,
    dish_rotation_speed = opts.dish_rotation_speed,
    power_zone = power_zone,
    radar_zone = radar_zone,
    ground_zone = opts.ground_zone,
    game_tick = game_tick,
  })

  local tree = SpokeTree.spawn_manual(radar)
  tree:flush()
  self.tree = tree

  return {
    tree = tree,
    root = root,
    root_tree = root_tree,
    game_tick = game_tick,
    power_zone = power_zone,
    radar_zone = radar_zone,
    entity = entity,
    radar = radar,
  }
end

local function advance(ctx, seconds, step)
  ctx.game_tick:advance(seconds, step)
  ctx.tree:flush()
end

-- 无头电网通电：先 tick 一次让 PowerNode 发现 parent 并 mount debounce phase，
-- 再等 debounce 落电。与 power_node_test 的两段 advance 一致。
local function power_on(ctx)
  advance(ctx, STEP)
  advance(ctx, DEBOUNCE)
end

function TestRadar:test_hover_info_content()
  local ctx = make_context(self)
  local info = ctx.radar.hover_info:now()
  lu.assertStrContains(info.description, "RADAR")
  lu.assertStrContains(info.description, "Reveals enemies inside its coverage")
  lu.assertStrContains(info.description, "Turrets cannot fire at enemies")
  lu.assertEquals(info.coverage, "Radar")
  lu.assertIs(info.power_node, ctx.radar.power_node)
end

function TestRadar:test_radar_zone_collider_appears_when_powered()
  local ctx = make_context(self)
  power_on(ctx)

  local hits = ctx.radar_zone:query({ center = { x = 2, y = 0, z = 0 }, radius = 1 })
  lu.assertEquals(#hits, 1)
  lu.assertEquals(hits[1].owner, ctx.radar)
end

function TestRadar:test_radar_zone_collider_disappears_when_node_disabled()
  local ctx = make_context(self)
  power_on(ctx)

  local hits = ctx.radar_zone:query({ center = { x = 2, y = 0, z = 0 }, radius = 1 })
  lu.assertEquals(#hits, 1)

  -- 禁用雷达自身 PowerNode，退出电网。
  ctx.radar.power_node.is_enabled:set(false)
  advance(ctx, STEP)

  hits = ctx.radar_zone:query({ center = { x = 2, y = 0, z = 0 }, radius = 1 })
  lu.assertEquals(#hits, 0)
end

function TestRadar:test_radar_zone_collider_disappears_when_root_disabled()
  local ctx = make_context(self)
  power_on(ctx)

  local hits = ctx.radar_zone:query({ center = { x = 2, y = 0, z = 0 }, radius = 1 })
  lu.assertEquals(#hits, 1)

  -- 断开上游 root 供电，下游经 debounce 后断电；先 flush 让 debounce phase mount。
  ctx.root.is_enabled:set(false)
  ctx.tree:flush()
  advance(ctx, DEBOUNCE)

  hits = ctx.radar_zone:query({ center = { x = 2, y = 0, z = 0 }, radius = 1 })
  lu.assertEquals(#hits, 0)
end

function TestRadar:test_dish_rotation_advances_with_game_tick()
  local ctx = make_context(self)
  power_on(ctx)

  local dish = find_dish()
  lu.assertNotNil(dish)

  local rot_before = dish:get_rotation()
  advance(ctx, 1)
  local rot_after = dish:get_rotation()

  lu.assertTrue(rot_after > rot_before)
  -- 默认 90°/s = π/2 rad/s，1 秒增长 π/2。
  lu.assertAlmostEquals(rot_after - rot_before, math.pi / 2, 1e-6)
end

function TestRadar:test_dish_destroyed_on_cleanup()
  local ctx = make_context(self)
  power_on(ctx)

  local dish = find_dish()
  lu.assertNotNil(dish)
  local dish_id = dish.id

  ctx.tree:dispose()
  self.tree = nil

  lu.assertNil(host.entity.by_id[dish_id])
end
