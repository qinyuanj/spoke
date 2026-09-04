-- GameRootFull 组合根测试：验证 Pool、BoardInteractions、四建筑 specs、
-- SideBar interactions 与波次变体键都被正确装配。
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local GameTick = require("examples.base_defence.game_tick")
local GameRootFull = require("examples.base_defence.game_root_full")
local host = require("examples.base_defence.host_mock")
local fixtures = require("tests.examples.base_defence.fixtures")

TestGameRootFull = {}

function TestGameRootFull:setUp()
  fixtures.reset_host()
end

function TestGameRootFull:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  fixtures.reset_host()
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.05)
  local cfg = fixtures.game_config(opts)
  local root = GameRootFull.new({
    host = host,
    game_tick = game_tick,
    game_state = cfg.game_state,
    wave_director = cfg.wave_director,
    enemy = cfg.enemy,
    resources = cfg.resources,
    building_specs = opts.building_specs,
  })
  local tree = SpokeTree.spawn_manual(root)
  tree:flush()
  self.tree = tree
  return {
    root = root,
    tree = tree,
    game_tick = game_tick,
    game_state = root.game_state,
    wave_director = root.wave_director,
    pool = root.pool,
    specs = root.building_specs,
    interactions = root.board_interactions,
  }
end

function TestGameRootFull:test_composition_wires_all_pieces()
  local ctx = make_context(self)
  lu.assertNotNil(ctx.game_state)
  lu.assertNotNil(ctx.game_state.power_zone)
  lu.assertNotNil(ctx.game_state.ground_zone)
  lu.assertNotNil(ctx.game_state.radar_zone)
  lu.assertNotNil(ctx.game_state.turret_zone)
  lu.assertNotNil(ctx.game_state.repair_zone)
  lu.assertNotNil(ctx.game_state.enemy_zone)
  lu.assertNotNil(ctx.root.core)
  lu.assertNotNil(ctx.pool)
  lu.assertNotNil(ctx.specs.relay)
  lu.assertNotNil(ctx.specs.radar)
  lu.assertNotNil(ctx.specs.turret)
  lu.assertNotNil(ctx.specs.repair)
  lu.assertNotNil(ctx.interactions)
  lu.assertNotNil(ctx.root.input_signals)
  lu.assertNotNil(ctx.root.side_bar)
  lu.assertNotNil(ctx.root.status_ui)
  lu.assertNotNil(ctx.root.announcer)
end

function TestGameRootFull:test_placement_spawns_building_and_deducts_money()
  local ctx = make_context(self, {
    start_money = 200,
    resources = {
      { position = { x = 10, y = 0, z = 10 }, start_resources = 1000, collect_time = 100 },
    },
  })
  ctx.game_state:start_game()
  ctx.tree:flush()

  lu.assertEquals(ctx.game_state.money:now(), 200)

  -- 在 Core 电力覆盖内放置 turret（避开默认矿点位置）。
  ctx.interactions.placing:set(ctx.specs.turret)
  ctx.tree:flush()
  host.input.set_mouse_world_point({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertTrue(ctx.interactions.placement_valid:now())

  host.input.click_left({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertEquals(ctx.game_state.money:now(), 100)
  lu.assertNil(ctx.interactions.placing:now())

  local turret_count = 0
  for _, e in pairs(host.entity.by_id) do
    if e:is_active() and e.prefab == "turret" then
      turret_count = turret_count + 1
    end
  end
  lu.assertEquals(turret_count, 1)
end

function TestGameRootFull:test_wave_uses_enemy_prefab_variant()
  local ctx = make_context(self, {
    lull_duration = 1,
    front_reveal_time = 1,
    spawn_interval = 0.1,
    enemy_count = 1,
    waves = {
      { enemy = { prefab = "heavy" } },
    },
    enemy = { move_speed = 0 },
    resources = {
      { position = { x = 10, y = 0, z = 10 }, start_resources = 1000, collect_time = 100 },
    },
  })
  ctx.game_state:start_game()
  ctx.tree:flush()

  -- 先推进过平静期并 flush，让 assault 阶段挂载。
  ctx.game_tick:advance(2)
  ctx.tree:flush()
  -- 再给 assault coroutine 一个 tick 让它生成敌人。
  ctx.game_tick:advance(1)
  ctx.tree:flush()

  lu.assertEquals(#ctx.root.enemies, 1)
  lu.assertEquals(ctx.root.enemies[1].entity.prefab, "heavy")
  lu.assertEquals(ctx.root.enemies[1].prefab, "heavy")
end

function TestGameRootFull:test_building_death_recycles_in_full_game()
  local ctx = make_context(self, {
    start_money = 200,
    resources = {
      { position = { x = 10, y = 0, z = 10 }, start_resources = 1000, collect_time = 100 },
    },
  })
  ctx.game_state:start_game()
  ctx.tree:flush()

  ctx.interactions.placing:set(ctx.specs.relay)
  ctx.tree:flush()
  host.input.set_mouse_world_point({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()
  host.input.click_left({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  local inst
  for _, e in pairs(host.entity.by_id) do
    if e:is_active() and e.prefab == "relay" then
      -- 找到 pool 记录
      for _, record in pairs(ctx.pool._live_by_entity_id) do
        if record.entity == e then
          inst = { entity = e, spec = record.spec, epoch = record.epoch }
        end
      end
    end
  end
  lu.assertNotNil(inst)
  local entity_id = inst.entity.id

  inst.epoch.health:damage(1000)
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertFalse(inst.entity:is_active())
  lu.assertEquals(ctx.pool:idle_count("relay"), 1)

  -- 复用同一实体再次放置。
  ctx.interactions.placing:set(ctx.specs.relay)
  ctx.tree:flush()
  host.input.set_mouse_world_point({ x = -2, y = 0, z = -2 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()
  host.input.click_left({ x = -2, y = 0, z = -2 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  local reused_id
  for _, e in pairs(host.entity.by_id) do
    if e:is_active() and e.prefab == "relay" then
      reused_id = e.id
    end
  end
  lu.assertEquals(reused_id, entity_id)
end
