-- wave_director 测试
local lu = require("luaunit")
local State = require("src.spoke.reactive.state")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local GameTick = require("examples.base_defence.game_tick")
require("examples.base_defence.coroutine")
local WaveDirector = require("examples.base_defence.wave_director")

TestWaveDirector = {}

local function make_game_state(opts)
  opts = opts or {}
  return {
    mode = State.new("mode", opts.mode or "Pregame"),
    level_bounds = function()
      return {
        min = { x = -20, z = -20 },
        max = { x = 20, z = 20 },
        center = { x = 0, z = 0 },
      }
    end,
    core = {
      health = { is_alive = State.new("core_alive", true) },
    },
  }
end

local function make_spawner()
  local spawned = {}
  local function spawn_enemy(front, position)
    local handle = {
      front = front,
      position = position,
      health = { is_alive = State.new("enemy_alive", true) },
      drop = function() end,
    }
    spawned[#spawned + 1] = handle
    return handle
  end
  return spawn_enemy, spawned
end

local function make_tree(opts)
  opts = opts or {}
  local game_state = make_game_state({ mode = opts.mode })
  local game_tick = GameTick.new(opts.step or 0.1)
  local spawn_enemy, spawned = make_spawner()
  local director = WaveDirector.new({
    game_state = game_state,
    game_tick = game_tick,
    lull_duration = opts.lull_duration or 8,
    front_reveal_time = opts.front_reveal_time or 5,
    spawn_interval = opts.spawn_interval or 1,
    enemy_count = opts.enemy_count or 4,
    spawn_margin = opts.spawn_margin or 2,
    spawn_enemy = spawn_enemy,
    pick_front = opts.pick_front or function() return "South" end,
    enemy = opts.enemy,
    waves = opts.waves,
  })
  local tree = SpokeTree.spawn("root", director)
  return {
    tree = tree,
    game_state = game_state,
    game_tick = game_tick,
    director = director,
    spawned = spawned,
  }
end

function TestWaveDirector.test_initial_wave_status()
  local ctx = make_tree()
  local wave = ctx.director.wave:now()
  lu.assertEquals(wave.number, 1)
  lu.assertEquals(wave.front, "None")
  lu.assertEquals(wave.starts_in, 8)
  ctx.tree:dispose()
end

function TestWaveDirector.test_nothing_happens_while_pregame()
  local ctx = make_tree({ mode = "Pregame", step = 1 })
  ctx.game_tick:advance(10)
  lu.assertEquals(#ctx.spawned, 0)
  local wave = ctx.director.wave:now()
  lu.assertEquals(wave.front, "None")
  lu.assertEquals(wave.starts_in, 8)
  ctx.tree:dispose()
end

function TestWaveDirector.test_lull_counts_down_when_playing()
  local ctx = make_tree({ mode = "Playing", lull_duration = 8, step = 1 })
  lu.assertEquals(ctx.director.wave:now().starts_in, 8)
  ctx.game_tick:advance(1)
  lu.assertEquals(ctx.director.wave:now().starts_in, 7)
  ctx.game_tick:advance(3)
  lu.assertEquals(ctx.director.wave:now().starts_in, 4)
  ctx.tree:dispose()
end

function TestWaveDirector.test_front_revealed_when_remaining_leq_front_reveal_time()
  local ctx = make_tree({ mode = "Playing", lull_duration = 8, front_reveal_time = 5, step = 1 })
  lu.assertEquals(ctx.director.wave:now().front, "None")
  ctx.game_tick:advance(2) -- remaining ~6, starts_in 6
  lu.assertEquals(ctx.director.wave:now().front, "None")
  ctx.game_tick:advance(1) -- remaining ~5, starts_in 5
  lu.assertEquals(ctx.director.wave:now().front, "South")
  ctx.game_tick:advance(1) -- remaining ~4, starts_in 4
  lu.assertEquals(ctx.director.wave:now().front, "South")
  ctx.tree:dispose()
end

function TestWaveDirector.test_wave_started_fires_when_countdown_reaches_zero()
  local ctx = make_tree({ mode = "Playing", lull_duration = 3, step = 1 })
  local started = {}
  ctx.director.wave_started:subscribe(function(w) started[#started + 1] = w end)
  ctx.game_tick:advance(3)
  lu.assertEquals(#started, 1)
  lu.assertEquals(started[1].number, 1)
  lu.assertEquals(started[1].front, "South")
  lu.assertEquals(started[1].starts_in, 0)
  ctx.tree:dispose()
end

function TestWaveDirector.test_assault_spawns_enemy_count()
  local ctx = make_tree({ mode = "Playing", lull_duration = 2, enemy_count = 4, spawn_interval = 0.5, step = 0.5 })
  ctx.game_tick:advance(2)
  lu.assertEquals(ctx.director.wave:now().starts_in, 0)
  lu.assertEquals(#ctx.spawned, 0)
  ctx.game_tick:tick(0.5)
  lu.assertEquals(#ctx.spawned, 1)
  ctx.game_tick:tick(0.5)
  lu.assertEquals(#ctx.spawned, 2)
  ctx.game_tick:tick(0.5)
  lu.assertEquals(#ctx.spawned, 3)
  ctx.game_tick:tick(0.5)
  lu.assertEquals(#ctx.spawned, 4)
  ctx.tree:dispose()
end

function TestWaveDirector.test_spawns_on_chosen_front_outside_bounds()
  local ctx = make_tree({
    mode = "Playing",
    lull_duration = 2,
    enemy_count = 1,
    spawn_interval = 0.5,
    step = 0.5,
    pick_front = function() return "East" end,
  })
  ctx.game_tick:advance(2.5)
  lu.assertEquals(#ctx.spawned, 1)
  lu.assertEquals(ctx.spawned[1].front, "East")
  local p = ctx.spawned[1].position
  lu.assertAlmostEquals(p.x, 22, 1e-9) -- max.x + margin
  lu.assertTrue(p.z >= -20 and p.z <= 20)
  ctx.tree:dispose()
end

function TestWaveDirector.test_wave_defeated_when_all_enemies_dead()
  local ctx = make_tree({ mode = "Playing", lull_duration = 2, enemy_count = 2, spawn_interval = 0.5, step = 0.5 })
  local defeated = {}
  ctx.director.wave_defeated:subscribe(function(w) defeated[#defeated + 1] = w end)
  ctx.game_tick:advance(4) -- spawn both
  lu.assertEquals(#ctx.spawned, 2)
  lu.assertEquals(#defeated, 0)
  ctx.spawned[1].health.is_alive:set(false)
  lu.assertEquals(#defeated, 0)
  ctx.spawned[2].health.is_alive:set(false)
  lu.assertEquals(#defeated, 1)
  lu.assertEquals(defeated[1].number, 1)
  lu.assertEquals(defeated[1].front, "South")
  lu.assertEquals(defeated[1].starts_in, 0)
  ctx.tree:dispose()
end

function TestWaveDirector.test_resets_to_next_lull_after_defeat()
  -- lull_duration > front_reveal_time，清场后下一波应先从 front="None" 开始倒计时。
  local ctx = make_tree({ mode = "Playing", lull_duration = 6, front_reveal_time = 5, enemy_count = 1, spawn_interval = 0.5, step = 0.5 })
  ctx.game_tick:advance(6.5)
  -- 敌人已生成，但 coroutine 仍在 spawn_interval 等待中，done_spawning 尚未 true。
  ctx.spawned[1].health.is_alive:set(false)
  lu.assertEquals(ctx.director.wave:now().starts_in, 0) -- 仍处于来袭阶段
  -- 再推进一帧让 assault coroutine 结束，触发 wave_defeated 并进入下一波平静期。
  ctx.game_tick:advance(0.5)
  local wave = ctx.director.wave:now()
  lu.assertEquals(wave.number, 2)
  lu.assertEquals(wave.front, "None")
  lu.assertEquals(wave.starts_in, 6)
  ctx.tree:dispose()
end

-- #44: without an injected pick_front, the default direction is a
-- deterministic function of the wave number (upstream randomizes per wave),
-- so consecutive waves must not always come from South.
function TestWaveDirector.test_default_front_is_deterministic_and_varies_per_wave()
  local game_state = make_game_state({ mode = "Playing" })
  local game_tick = GameTick.new(1)
  local spawn_enemy, spawned = make_spawner()
  local director = WaveDirector.new({
    game_state = game_state,
    game_tick = game_tick,
    lull_duration = 1,
    front_reveal_time = 1,
    spawn_interval = 1,
    enemy_count = 1,
    spawn_margin = 2,
    spawn_enemy = spawn_enemy,
    -- no pick_front: exercises the wave-seeded default
  })
  local tree = SpokeTree.spawn("root", director)

  game_tick:advance(1)
  local wave1 = director.wave:now()
  lu.assertNotEquals(wave1.front, "None")
  lu.assertTrue(
    wave1.front == "West" or wave1.front == "East"
      or wave1.front == "South" or wave1.front == "North",
    "default front must be a valid front")

  -- 波 1 进攻：先让敌人生成（spawn_interval 后），杀掉进入波 2，再跑完波 2 的 lull。
  game_tick:advance(2)
  lu.assertEquals(#spawned, 1)
  spawned[1].health.is_alive:set(false)
  game_tick:advance(1)
  lu.assertEquals(director.wave:now().number, 2)
  game_tick:advance(1)
  local wave2 = director.wave:now()
  lu.assertNotEquals(wave2.front, "None")
  lu.assertNotEquals(wave2.front, wave1.front,
    "deterministic wave-seeded pick must vary across waves")

  tree:dispose()
end

-- #44: the wave-start front follows the last published lull front (upstream
-- wave.Now.Front); when the time step skips the reveal window entirely, the
-- wave starts with front "None" instead of an unconditional front.
function TestWaveDirector.test_wave_starts_with_none_front_when_reveal_window_skipped()
  local ctx = make_tree({
    mode = "Playing",
    lull_duration = 8,
    front_reveal_time = 5,
    step = 9, -- single step jumps from remaining 8 straight past 0
  })
  local started = {}
  ctx.director.wave_started:subscribe(function(w)
    started[#started + 1] = w
  end)

  ctx.game_tick:advance(9)

  lu.assertEquals(#started, 1)
  lu.assertEquals(started[1].front, "None")

  ctx.tree:dispose()
end

function TestWaveDirector.test_wave_enemy_config_uses_global_fallback()
  local ctx = make_tree({
    mode = "Playing",
    lull_duration = 1,
    front_reveal_time = 1,
    spawn_interval = 1,
    enemy_count = 3,
    enemy = { prefab = "standard", max_hp = 20 },
  })
  ctx.game_tick:advance(1)

  local cfg = ctx.director:wave_enemy_config()
  lu.assertEquals(cfg.enemy_count, 3)
  lu.assertEquals(cfg.spawn_interval, 1)
  lu.assertEquals(cfg.prefab, "standard")
  lu.assertEquals(cfg.max_hp, 20)

  ctx.tree:dispose()
end

function TestWaveDirector.test_wave_enemy_config_uses_per_wave_overrides()
  local ctx = make_tree({
    mode = "Playing",
    lull_duration = 1,
    front_reveal_time = 1,
    spawn_interval = 1,
    enemy_count = 1,
    enemy = { prefab = "standard", max_hp = 20, move_speed = 2 },
    waves = {
      { enemy_count = 3, spawn_interval = 0.2, enemy = { prefab = "small", max_hp = 10 } },
      { enemy_count = 1, enemy = { prefab = "heavy", max_hp = 50, move_speed = 1 } },
    },
  })
  ctx.game_tick:advance(1)

  -- Wave 1 使用覆盖值，未覆盖字段回退全局。
  local cfg1 = ctx.director:wave_enemy_config()
  lu.assertEquals(cfg1.enemy_count, 3)
  lu.assertEquals(cfg1.spawn_interval, 0.2)
  lu.assertEquals(cfg1.prefab, "small")
  lu.assertEquals(cfg1.max_hp, 10)
  lu.assertEquals(cfg1.move_speed, 2)

  -- 推进到波 2：等波 1 敌人生成后清场。
  ctx.game_tick:advance(1)
  lu.assertEquals(#ctx.spawned, 3)
  for _, e in ipairs(ctx.spawned) do
    e.health.is_alive:set(false)
  end
  ctx.game_tick:advance(1.5)
  lu.assertEquals(ctx.director.wave:now().number, 2)

  local cfg2 = ctx.director:wave_enemy_config()
  lu.assertEquals(cfg2.enemy_count, 1)
  lu.assertEquals(cfg2.spawn_interval, 1) -- 全局回退
  lu.assertEquals(cfg2.prefab, "heavy")
  lu.assertEquals(cfg2.max_hp, 50)
  lu.assertEquals(cfg2.move_speed, 1)

  ctx.tree:dispose()
end

function TestWaveDirector.test_spawn_enemy_receives_wave_enemy_config()
  local received = {}
  local function spawn_enemy(front, position, wave_cfg)
    local handle = {
      front = front,
      position = position,
      wave_cfg = wave_cfg,
      health = { is_alive = State.new("enemy_alive", true) },
      drop = function() end,
    }
    received[#received + 1] = handle
    return handle
  end

  local game_state = make_game_state({ mode = "Playing" })
  local game_tick = GameTick.new(1)
  local director = WaveDirector.new({
    game_state = game_state,
    game_tick = game_tick,
    lull_duration = 1,
    front_reveal_time = 1,
    spawn_interval = 1,
    enemy_count = 1,
    spawn_enemy = spawn_enemy,
    waves = {
      { enemy = { prefab = "heavy", max_hp = 99 } },
    },
  })
  local tree = SpokeTree.spawn("root", director)

  game_tick:advance(2)
  lu.assertEquals(#received, 1)
  lu.assertEquals(received[1].wave_cfg.prefab, "heavy")
  lu.assertEquals(received[1].wave_cfg.max_hp, 99)

  tree:dispose()
end
