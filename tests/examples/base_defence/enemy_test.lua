-- Enemy 单位测试
local lu = require("luaunit")
local State = require("src.spoke.reactive.state")
local Trigger = require("src.spoke.reactive.trigger")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime")
local GameTick = require("examples.base_defence.game_tick")
local host = require("examples.base_defence.host_mock")
local CollisionWorld = require("examples.base_defence.collision")

-- 伪造 Health 模块，仅满足 Enemy 消费的固定 seam：
--   Health.attach(s, { max_hp = n }) -> h
--   h.hp_fraction / h.is_alive / h.damaged
--   h:damage(amount) / h:repair(amount)
local FakeHealth = {}
FakeHealth.__index = FakeHealth

function FakeHealth.attach(s, config)
  local max_hp = (config and config.max_hp) or 10
  local self = setmetatable({
    max_hp = max_hp,
    accumulated_damage = 0,
    hp_fraction = State.new(1),
    is_alive = State.new(true),
    damaged = Trigger.new(),
  }, FakeHealth)

  local function reset()
    self.accumulated_damage = 0
    self.hp_fraction:set(1)
    self.is_alive:set(true)
  end

  if s and type(s.on_cleanup) == "function" then
    s:on_cleanup(reset)
  end

  return self
end

function FakeHealth:damage(amount)
  if not self.is_alive:now() then
    return
  end
  local dmg = math.max(0, amount or 0)
  self.accumulated_damage = self.accumulated_damage + dmg
  self.damaged:invoke(dmg)
  local hp = math.max(0, self.max_hp - self.accumulated_damage)
  self.hp_fraction:set(hp / self.max_hp)
  if hp <= 0 then
    self.is_alive:set(false)
  end
end

function FakeHealth:repair(amount)
  if not self.is_alive:now() then
    return
  end
  local amt = math.max(0, amount or 0)
  self.accumulated_damage = math.max(0, self.accumulated_damage - amt)
  local hp = self.max_hp - self.accumulated_damage
  self.hp_fraction:set(hp / self.max_hp)
end

package.loaded["examples.base_defence.health"] = FakeHealth

local Enemy = require("examples.base_defence.enemy")

local function make_game_state(core_pos)
  local core_entity = host.entity.spawn("core", core_pos or { x = 0, y = 0, z = 0 })
  local core_health = FakeHealth.attach(nil, { max_hp = 50 })
  return {
    core = {
      entity = core_entity,
      health = core_health,
    },
  }
end

local function make_enemy(config)
  local full = {
    host = host,
    game_tick = config.game_tick or GameTick.new(0.1),
    game_state = config.game_state,
    position = config.position or { x = 10, y = 0, z = 0 },
    max_hp = config.max_hp or 10,
    move_speed = config.move_speed or 2,
    stop_distance = config.stop_distance or 1.2,
    fire_rate = config.fire_rate or 1,
    damage = config.damage or 5,
    enemy_zone = config.enemy_zone,
    radar_zone = config.radar_zone,
    radius = config.radius,
  }
  return Enemy.new(full)
end

TestEnemy = {}

function TestEnemy.test_spawns_entity_at_config_position_and_exposes_health()
  local tick = GameTick.new(0.1)
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 5, y = 1, z = -3 },
    max_hp = 20,
  }))
  local enemy = tree.main

  lu.assertNotNil(enemy.entity)
  lu.assertEquals(enemy.entity.prefab, "enemy")
  lu.assertEquals(enemy.entity:get_position(), { x = 5, y = 1, z = -3 })
  lu.assertNotNil(enemy.health)
  lu.assertEquals(enemy.health.max_hp, 20)
  lu.assertTrue(enemy.health.is_alive:now())

  tree:dispose()
end

function TestEnemy.test_moves_toward_core_at_move_speed()
  local tick = GameTick.new(0.1)
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 4, y = 0, z = 0 },
    move_speed = 2,
    stop_distance = 1.2,
  }))

  -- 第一帧 dt=0.1，移动 0.2；初始位置 4，结束后 3.8
  tick:tick(0.1)
  local p = tree.main.entity:get_position()
  lu.assertAlmostEquals(p.x, 3.8, 1e-9)
  lu.assertEquals(p.y, 0)
  lu.assertEquals(p.z, 0)

  -- 再推进一帧，共移动 0.4
  tick:tick(0.1)
  p = tree.main.entity:get_position()
  lu.assertAlmostEquals(p.x, 3.6, 1e-9)

  tree:dispose()
end

function TestEnemy.test_stops_at_stop_distance()
  local tick = GameTick.new(0.1)
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 1.5, y = 0, z = 0 },
    move_speed = 2,
    stop_distance = 1.2,
    fire_rate = 10, -- 快速攻击，避免等待影响断言
  }))

  -- 初始距离 1.5 > 1.2，移动 0.1 帧后应到达 1.3
  tick:tick(0.1)
  local p = tree.main.entity:get_position()
  lu.assertAlmostEquals(p.x, 1.3, 1e-9)

  -- 下一帧若继续移动会越过 stop_distance，应恰好停在 1.2
  tick:tick(0.1)
  p = tree.main.entity:get_position()
  lu.assertAlmostEquals(p.x, 1.2, 1e-9)

  -- 再推进多帧，位置应保持在 1.2
  tick:advance(1.0, 0.1)
  p = tree.main.entity:get_position()
  lu.assertAlmostEquals(p.x, 1.2, 1e-9)

  tree:dispose()
end

function TestEnemy.test_attacks_core_at_fire_rate()
  local tick = GameTick.new(0.1)
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 1.0, y = 0, z = 0 }, -- 已在 stop_distance 内
    move_speed = 2,
    stop_distance = 1.2,
    fire_rate = 2, -- 每 0.5 秒攻击一次
    damage = 5,
  }))

  -- mount 时 coroutine 进入等待，时间 0；0.5 秒后第一次攻击
  tick:advance(0.5, 0.1)
  lu.assertAlmostEquals(gs.core.health.accumulated_damage, 5, 1e-9)

  -- 第一次攻击后会 yield 一帧再进入下一次等待，因此第二次攻击在 1.1 秒
  tick:advance(0.6, 0.1)
  lu.assertAlmostEquals(gs.core.health.accumulated_damage, 10, 1e-9)

  tree:dispose()
end

function TestEnemy.test_death_destroys_entity()
  local tick = GameTick.new(0.1)
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 10, y = 0, z = 0 },
    max_hp = 10,
  }))
  local enemy = tree.main
  local entity_id = enemy.entity.id

  lu.assertNotNil(host.entity.by_id[entity_id])

  enemy.health:damage(20)
  -- Auto tree 同步刷新，死亡 Phase 应立即销毁实体
  lu.assertNil(host.entity.by_id[entity_id])

  tree:dispose()
end

function TestEnemy.test_detach_destroys_alive_entity()
  local tick = GameTick.new(0.1)
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 10, y = 0, z = 0 },
    max_hp = 10,
  }))
  local enemy = tree.main
  local entity_id = enemy.entity.id

  lu.assertNotNil(host.entity.by_id[entity_id])
  tree:dispose()
  lu.assertNil(host.entity.by_id[entity_id])
end

function TestEnemy.test_is_tracked_defaults_true_without_radar_zone()
  local tick = GameTick.new(0.1)
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 10, y = 0, z = 0 },
  }))
  local enemy = tree.main

  lu.assertTrue(enemy.is_tracked:now())

  tree:dispose()
end

function TestEnemy.test_is_tracked_defaults_false_with_radar_zone()
  local tick = GameTick.new(0.1)
  local radar_zone = CollisionWorld.new()
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 10, y = 0, z = 0 },
    radar_zone = radar_zone,
    radius = 1,
  }))
  local enemy = tree.main

  lu.assertFalse(enemy.is_tracked:now())

  tree:dispose()
end

function TestEnemy.test_radar_zone_enters_range_sets_tracked()
  local tick = GameTick.new(0.1)
  local radar_zone = CollisionWorld.new()
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 10, y = 0, z = 0 },
    radar_zone = radar_zone,
    radius = 1,
  }))
  local enemy = tree.main

  radar_zone:add_collider({ name = "radar" }, function()
    return { center = { x = 10, y = 0, z = 0 }, radius = 5 }
  end)
  radar_zone:tick()
  SpokeRuntime.try_flush()

  lu.assertTrue(enemy.is_tracked:now())

  tree:dispose()
end

function TestEnemy.test_radar_zone_leaves_range_clears_tracked()
  local tick = GameTick.new(0.1)
  local radar_zone = CollisionWorld.new()
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 10, y = 0, z = 0 },
    radar_zone = radar_zone,
    radius = 1,
  }))
  local enemy = tree.main

  local radar_pos = { x = 10, y = 0, z = 0 }
  radar_zone:add_collider({ name = "radar" }, function()
    return { center = radar_pos, radius = 5 }
  end)
  radar_zone:tick()
  SpokeRuntime.try_flush()
  lu.assertTrue(enemy.is_tracked:now())

  radar_pos.x = 100
  radar_zone:tick()
  SpokeRuntime.try_flush()
  lu.assertFalse(enemy.is_tracked:now())

  tree:dispose()
end

function TestEnemy.test_enemy_zone_registration_discovered_by_sensor()
  local tick = GameTick.new(0.1)
  local zone = CollisionWorld.new()
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 5, y = 0, z = 0 },
    enemy_zone = zone,
    radius = 1,
  }))
  local enemy = tree.main

  tick:tick(0.1)
  local sensor = zone:add_sensor(function()
    return { center = { x = 5, y = 0, z = 0 }, radius = 1.5 }
  end)
  zone:tick()

  lu.assertEquals(#sensor.overlaps:now(), 1)
  lu.assertEquals(sensor.overlaps:now()[1].owner, enemy)

  tree:dispose()
end

function TestEnemy.test_enemy_zone_removed_on_death()
  local tick = GameTick.new(0.1)
  local zone = CollisionWorld.new()
  local gs = make_game_state({ x = 0, y = 0, z = 0 })
  local tree = SpokeTree.spawn(make_enemy({
    game_tick = tick,
    game_state = gs,
    position = { x = 5, y = 0, z = 0 },
    enemy_zone = zone,
    radius = 1,
  }))
  local enemy = tree.main

  tick:tick(0.1)
  local sensor = zone:add_sensor(function()
    return { center = { x = 5, y = 0, z = 0 }, radius = 1.5 }
  end)
  zone:tick()
  lu.assertEquals(#sensor.overlaps:now(), 1)

  enemy.health:damage(20)
  zone:tick()

  lu.assertEquals(#sensor.overlaps:now(), 0)

  tree:dispose()
end
