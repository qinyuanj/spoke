-- Turret 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local State = spoke.State
local host = require("examples.base_defence.host_mock")
local CollisionWorld = require("examples.base_defence.collision")
local GameTick = require("examples.base_defence.game_tick")
local PowerNode = require("examples.base_defence.power_node")

-- enemy_test 会注入 Health stub，Turret/Building 需要真实 Health，
-- 因此在加载本模块前重置缓存。
package.loaded["examples.base_defence.health"] = nil
package.loaded["examples.base_defence.building"] = nil
package.loaded["examples.base_defence.turret"] = nil
local Turret = require("examples.base_defence.turret")

TestTurret = {}

function TestTurret:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
end

function TestTurret:tearDown()
  if self.turret_tree then
    self.turret_tree:dispose()
    self.turret_tree = nil
  end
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

local function make_enemy_health(max_hp, is_tracked)
  local self = {
    max_hp = max_hp,
    accumulated = 0,
    dead = false,
  }
  function self:damage(amount)
    if self.dead then
      return
    end
    self.accumulated = self.accumulated + amount
    if self.accumulated >= self.max_hp then
      self.dead = true
      if is_tracked then
        is_tracked:set(false)
      end
    end
  end
  return self
end

local function make_enemy(pos, max_hp, tracked)
  local is_tracked = State.new(tracked ~= false)
  local entity = host.entity.spawn("enemy", pos)
  local health = make_enemy_health(max_hp or 10, is_tracked)
  return {
    is_tracked = is_tracked,
    health = health,
    entity = entity,
  }
end

local function make_context(self, opts)
  opts = opts or {}
  package.loaded["examples.base_defence.health"] = nil
  package.loaded["examples.base_defence.building"] = nil
  package.loaded["examples.base_defence.turret"] = nil
  local FreshTurret = require("examples.base_defence.turret")

  local game_tick = GameTick.new(opts.step or 0.05)
  local entity = host.entity.spawn("turret", opts.position or { x = 0, y = 0, z = 0 })
  entity:set_rotation(opts.rotation or 0)

  local power_state
  if opts.power_state then
    power_state = opts.power_state
  elseif opts.power ~= false then
    power_state = State.new(true)
  end
  local power = power_state and { has_power = power_state } or nil

  local enemy_zone = opts.enemy_zone or CollisionWorld.new()
  local turret_zone = opts.turret_zone

  if enemy_zone then
    game_tick:listen(function(dt) enemy_zone:tick() end)
  end
  if turret_zone then
    game_tick:listen(function(dt) turret_zone:tick() end)
  end

  local turret = FreshTurret.new({
    host = host,
    entity = entity,
    max_hp = opts.max_hp or 10,
    display_name = opts.display_name or "Turret",
    game_tick = game_tick,
    power = power,
    enemy_zone = enemy_zone,
    turret_zone = turret_zone,
    ground_zone = opts.ground_zone,
    range = opts.range or 5,
    rotation_speed = opts.rotation_speed or math.pi,
    damage = opts.damage or 1,
    fire_rate = opts.fire_rate or 2,
    fire_angle = opts.fire_angle or math.rad(5),
    beam_flash_time = opts.beam_flash_time or 0.05,
    rng = opts.rng,
  })

  local tree = SpokeTree.spawn_manual(turret)
  tree:flush()
  self.tree = tree

  return {
    tree = tree,
    game_tick = game_tick,
    entity = entity,
    turret = turret,
    power_state = power_state,
    enemy_zone = enemy_zone,
    turret_zone = turret_zone,
  }
end

local function advance(ctx, seconds, step)
  ctx.game_tick:advance(seconds, step)
  ctx.tree:flush()
end

function TestTurret:test_hover_info_coverage_is_turret()
  local ctx = make_context(self)
  local info = ctx.turret.hover_info:now()
  lu.assertEquals(info.coverage, "Turret")
  lu.assertStrContains(info.description, "TURRET")
end

function TestTurret:test_rotates_toward_tracked_enemy()
  local ctx = make_context(self, { rotation = 0, step = 0.1 })
  local enemy = make_enemy({ x = 0, y = 0, z = 3 })
  ctx.enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)

  -- 第一帧发现目标并更新 target_direction；第二帧才开始转向。
  -- 目标角为 atan(3, 0) = pi/2，每 tick 最多转 pi * 0.1。
  advance(ctx, 0.1)
  advance(ctx, 0.1)
  local rot = ctx.entity:get_rotation()
  lu.assertTrue(rot > 0)
  lu.assertTrue(rot <= math.pi * 0.1 + 1e-9)
end

function TestTurret:test_fires_when_aligned_beam_flashes_and_applies_damage()
  local ctx = make_context(self, {
    rotation = 0,
    step = 0.1,
    fire_rate = 2,
    beam_flash_time = 0.05,
  })
  local enemy = make_enemy({ x = 4, y = 0, z = 0 })
  ctx.enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)
  local beam = host.eui.nodes["turret_" .. ctx.entity.id .. "_beam"]

  advance(ctx, 0.1)
  -- 第一帧已对准，开火，光束进入 flash。
  lu.assertTrue(beam.visible)
  lu.assertNotNil(beam.shape)
  lu.assertEquals(beam.shape.type, "line")
  lu.assertEquals(beam.shape.to, enemy.entity:get_position())

  advance(ctx, 0.1)
  -- flash 结束，光束隐藏，伤害落地。
  lu.assertFalse(beam.visible)
  lu.assertEquals(enemy.health.accumulated, ctx.turret.damage)

  -- 冷却期间不再开火。
  local before = enemy.health.accumulated
  advance(ctx, 0.2)
  lu.assertEquals(enemy.health.accumulated, before)
end

function TestTurret:test_does_not_fire_when_enemy_not_tracked()
  local ctx = make_context(self, { rotation = 0, step = 0.01 })
  local enemy = make_enemy({ x = 4, y = 0, z = 0 })
  enemy.is_tracked:set(false)
  ctx.enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)

  advance(ctx, 0.1)
  lu.assertEquals(enemy.health.accumulated, 0)
end

function TestTurret:test_does_not_fire_when_enemy_out_of_range()
  local ctx = make_context(self, { rotation = 0, range = 5, step = 0.01 })
  local enemy = make_enemy({ x = 6, y = 0, z = 0 })
  ctx.enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)

  advance(ctx, 0.1)
  lu.assertEquals(enemy.health.accumulated, 0)
end

function TestTurret:test_power_loss_stops_rotation_and_firing()
  local power_state = State.new(true)
  local ctx = make_context(self, {
    rotation = 0,
    step = 0.1,
    power_state = power_state,
  })
  local enemy = make_enemy({ x = 4, y = 0, z = 0 })
  ctx.enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)

  advance(ctx, 0.1)
  -- 开火并进入 flash，此时伤害尚未落地。
  local beam = host.eui.nodes["turret_" .. ctx.entity.id .. "_beam"]
  lu.assertTrue(beam.visible)

  advance(ctx, 0.1)
  lu.assertTrue(enemy.health.accumulated > 0)

  power_state:set(false)
  ctx.tree:flush()
  local rot_before = ctx.entity:get_rotation()
  local damage_before = enemy.health.accumulated

  advance(ctx, 0.5)
  -- 断电后 running phase 卸载，不再转向也不再开火。
  lu.assertEquals(ctx.entity:get_rotation(), rot_before)
  lu.assertEquals(enemy.health.accumulated, damage_before)

  power_state:set(true)
  ctx.tree:flush()
  advance(ctx, 0.1)
  advance(ctx, 0.1)
  -- 复电后恢复运转。
  lu.assertTrue(enemy.health.accumulated > damage_before)
end

function TestTurret:test_idle_wanders_with_injected_rng()
  local rng_calls = {}
  local rng = function(lo, hi)
    rng_calls[#rng_calls + 1] = { lo, hi }
    if #rng_calls == 1 then
      return 1 -- 等待 1 秒
    end
    return math.pi / 2 -- 方向角
  end

  local ctx = make_context(self, { rotation = 0, step = 0.1, rng = rng })

  -- 0.9 秒时仍在等待。
  advance(ctx, 0.9)
  lu.assertEquals(ctx.entity:get_rotation(), 0)

  -- 1.1 秒时已切换到新方向并转向。
  advance(ctx, 0.2)
  lu.assertTrue(ctx.entity:get_rotation() > 0)
end

function TestTurret:test_returns_to_idle_after_target_dies()
  local ctx = make_context(self, {
    rotation = 0,
    step = 0.1,
    damage = 10,
  })
  local enemy = make_enemy({ x = 4, y = 0, z = 0 }, 5)
  ctx.enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)
  local beam = host.eui.nodes["turret_" .. ctx.entity.id .. "_beam"]

  advance(ctx, 0.1)
  advance(ctx, 0.1)
  lu.assertEquals(enemy.health.accumulated, 10)
  lu.assertFalse(enemy.is_tracked:now())
  lu.assertFalse(beam.visible)

  -- 目标丢失后不再攻击。
  advance(ctx, 1)
  lu.assertEquals(enemy.health.accumulated, 10)
end

function TestTurret:test_turret_zone_collider_registered_and_removed()
  local zone = CollisionWorld.new()
  local ctx = make_context(self, { turret_zone = zone, step = 0.1 })

  advance(ctx, 0.1)
  local hits = zone:query({ center = { x = 0, y = 0, z = 0 }, radius = 1 })
  lu.assertEquals(#hits, 1)
  lu.assertEquals(hits[1].owner, ctx.turret)

  ctx.tree:dispose()
  self.tree = nil
  hits = zone:query({ center = { x = 0, y = 0, z = 0 }, radius = 1 })
  lu.assertEquals(#hits, 0)
end

function TestTurret:test_unpowered_via_grid_does_not_hunt_or_fire()
  local game_tick = GameTick.new(0.05)
  local power_zone = CollisionWorld.new()
  game_tick:listen(function(dt) power_zone:tick() end)

  local root = PowerNode.new({
    is_root = true,
    provide_range = 4,
    position = { x = 0, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })
  self.tree = SpokeTree.spawn(root)

  local enemy_zone = CollisionWorld.new()
  game_tick:listen(function(dt) enemy_zone:tick() end)

  -- turret 在 root 覆盖范围外，未通电。
  local entity = host.entity.spawn("turret", { x = 5, y = 0, z = 0 })
  local turret = Turret.new({
    host = host,
    entity = entity,
    max_hp = 10,
    game_tick = game_tick,
    power_zone = power_zone,
    enemy_zone = enemy_zone,
    range = 5,
    rotation_speed = math.pi,
    damage = 1,
    fire_rate = 2,
    fire_angle = math.rad(5),
    beam_flash_time = 0.05,
  })
  self.turret_tree = SpokeTree.spawn_manual(turret)
  self.turret_tree:flush()

  game_tick:advance(0.3)
  self.turret_tree:flush()

  lu.assertFalse(turret.power.has_power:now())

  local enemy = make_enemy({ x = 5, y = 0, z = 3 })
  enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)

  game_tick:advance(0.5)
  self.turret_tree:flush()

  lu.assertEquals(enemy.health.accumulated, 0)
end

function TestTurret:test_powered_via_grid_hunts_and_fires()
  local game_tick = GameTick.new(0.05)
  local power_zone = CollisionWorld.new()
  game_tick:listen(function(dt) power_zone:tick() end)

  local root = PowerNode.new({
    is_root = true,
    provide_range = 4,
    position = { x = 0, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })
  self.tree = SpokeTree.spawn(root)

  local enemy_zone = CollisionWorld.new()
  game_tick:listen(function(dt) enemy_zone:tick() end)

  -- turret 在 root 覆盖范围内，通电后应正常工作。
  local entity = host.entity.spawn("turret", { x = 2, y = 0, z = 0 })
  local turret = Turret.new({
    host = host,
    entity = entity,
    max_hp = 10,
    game_tick = game_tick,
    power_zone = power_zone,
    enemy_zone = enemy_zone,
    range = 5,
    rotation_speed = math.pi,
    damage = 1,
    fire_rate = 2,
    fire_angle = math.rad(5),
    beam_flash_time = 0.05,
  })
  self.turret_tree = SpokeTree.spawn_manual(turret)
  self.turret_tree:flush()

  -- power_zone 首次 tick 建立 parent；再推进 debounce 时间得电。
  game_tick:advance(0.05)
  self.turret_tree:flush()
  game_tick:advance(0.15)
  self.turret_tree:flush()

  lu.assertTrue(turret.power.has_power:now())

  local enemy = make_enemy({ x = 4, y = 0, z = 0 })
  enemy_zone:add_collider(enemy, function()
    return { center = enemy.entity:get_position(), radius = 0.5 }
  end)

  -- 一帧让 sensor 发现目标，再一帧让攻击协程完成开火/伤害落地。
  game_tick:advance(0.05)
  self.turret_tree:flush()
  game_tick:advance(0.05)
  self.turret_tree:flush()

  lu.assertTrue(enemy.health.accumulated > 0)
end

-- #44: the attack behaviour must use the beam node captured at init, not
-- re-fetch it from the mock's internal eui.nodes map; a host adapter that
-- only implements eui.node() (no nodes table) must suffice.
function TestTurret:test_attack_uses_captured_beam_node_not_mock_internal_map()
  -- eui 提供完整的方法面（node/destroy + 节点的 set_text/set_visible/
  -- set_fill/set_color/set_ring/set_line/set_active），但**没有** mock 的
  -- nodes 内部映射表：攻击行为必须用 init 阶段捕获的节点，而不是重查
  -- host.eui.nodes（#44）。
  local original_eui = host.eui
  local beam
  host.eui = {
    order = {},
    write_count = 0,
    node = function(path)
      local n = { path = path, text = "", visible = true }
      function n:set_text(t)
        self.text = t
        host.eui.write_count = host.eui.write_count + 1
      end
      function n:set_visible(v)
        self.visible = v
        host.eui.write_count = host.eui.write_count + 1
      end
      function n:set_fill(f)
        self.fill = f
        host.eui.write_count = host.eui.write_count + 1
      end
      function n:set_color(c)
        self.color = c
        host.eui.write_count = host.eui.write_count + 1
      end
      function n:set_ring(center, radius)
        self.shape = { type = "ring", center = center, radius = radius }
        host.eui.write_count = host.eui.write_count + 1
      end
      function n:set_line(from, to)
        self.shape = { type = "line", from = from, to = to }
        host.eui.write_count = host.eui.write_count + 1
      end
      function n:set_active(v)
        self.active = v
        host.eui.write_count = host.eui.write_count + 1
      end
      beam = n
      return n
    end,
    destroy = function() end,
  }

  local ok, error_value = pcall(function()
    local ctx = make_context(self, {
      rotation = 0,
      step = 0.1,
      fire_rate = 2,
      beam_flash_time = 0.05,
    })
    local enemy = make_enemy({ x = 4, y = 0, z = 0 })
    ctx.enemy_zone:add_collider(enemy, function()
      return { center = enemy.entity:get_position(), radius = 0.5 }
    end)
    advance(ctx, 0.1)
    lu.assertTrue(beam.visible, "beam flashes through the captured node")
    lu.assertEquals(beam.shape.to, enemy.entity:get_position())
  end)
  host.eui = original_eui
  if not ok then
    error(error_value, 0)
  end
end
