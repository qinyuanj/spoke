-- 05_BaseDefence 垂直切片端到端测试
--
-- 验收路径：开局 Pregame → start_game 进入 Playing → 平静倒计时 →
-- 一波敌人来袭 → 清场后进入下一波 / 矿点采空 Victory / 核心被毁 GameOver。
-- 使用确定性配置与 Manual 树，保证无头步进可复现。

local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local GameTick = require("examples.base_defence.game_tick")
local GameRoot = require("examples.base_defence.game_root")

TestVerticalSlice = {}

function TestVerticalSlice:setUp()
  self.host = require("examples.base_defence.host_mock")
  self.host.eui.nodes = {}
  self.host.eui.order = {}
  self.host.eui.write_count = 0
  self.host.entity.next_id = 1
  self.host.entity.by_id = {}
  self.host.input.reset_frame()
end

function TestVerticalSlice:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  self.host.eui.nodes = {}
  self.host.eui.order = {}
  self.host.eui.write_count = 0
  self.host.entity.next_id = 1
  self.host.entity.by_id = {}
end

-- 默认矿点：远离采空，让非胜利路径的测试始终有资源可采。
local function default_resources(opts)
  return opts.resources or {
    {
      position = { x = 2.5, y = 0, z = 0 },
      start_resources = 1000,
      collect_time = 100,
    },
  }
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.1)
  local root = GameRoot.new({
    host = self.host,
    game_tick = game_tick,
    game_state = {
      core_max_hp = opts.core_max_hp or 30,
      start_money = opts.start_money or 100,
      dimensions = opts.dimensions or { x = 40, z = 40 },
      core_position = opts.core_position or { x = 0, y = 0, z = 0 },
    },
    wave_director = {
      lull_duration = opts.lull_duration or 2,
      front_reveal_time = opts.front_reveal_time or 1,
      spawn_interval = opts.spawn_interval or 0.5,
      enemy_count = opts.enemy_count or 2,
      spawn_margin = opts.spawn_margin or 2,
      pick_front = opts.pick_front or function() return "South" end,
    },
    enemy = {
      max_hp = opts.enemy_max_hp or 10,
      move_speed = opts.enemy_move_speed or 5,
      stop_distance = opts.enemy_stop_distance or 1.2,
      fire_rate = opts.enemy_fire_rate or 2,
      damage = opts.enemy_damage or 10,
    },
    resources = default_resources(opts),
  })
  local tree = SpokeTree.spawn_manual(root)
  tree:flush()
  return {
    root = root,
    tree = tree,
    game_tick = game_tick,
    game_state = root.game_state,
    wave_director = root.wave_director,
  }
end

local function advance_and_flush(ctx, seconds)
  ctx.game_tick:advance(seconds)
  ctx.tree:flush()
end

function TestVerticalSlice:test_boot_is_pregame_with_hud()
  local ctx = make_context(self)

  lu.assertEquals(ctx.game_state.mode:now(), "Pregame")
  lu.assertNotNil(self.host.eui.nodes["hud/mode"])
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Pregame")
  lu.assertEquals(self.host.eui.nodes["hud/wave"].text, "Wave 1: in 2s")
  lu.assertEquals(self.host.eui.nodes["hud/money"].text, "Money: $0 (+0/s)")
  lu.assertEquals(self.host.eui.nodes["hud/core"].text, "Core: 100%")
end

function TestVerticalSlice:test_start_game_transitions_to_playing()
  local ctx = make_context(self)

  ctx.game_state:start_game()
  ctx.tree:flush()

  lu.assertEquals(ctx.game_state.mode:now(), "Playing")
  lu.assertEquals(ctx.game_state.money:now(), 100)
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Playing")
  -- 仍在平静期，倒计时继续显示
  lu.assertEquals(self.host.eui.nodes["hud/wave"].text, "Wave 1: in 2s")
end

function TestVerticalSlice:test_wave_starts_and_spawns_enemies()
  local ctx = make_context(self)
  local started = {}
  ctx.wave_director.wave_started:subscribe(function(w) started[#started + 1] = w end)

  ctx.game_state:start_game()
  ctx.tree:flush()

  -- 推进到 front 揭示
  advance_and_flush(ctx, 1.5)
  lu.assertEquals(ctx.wave_director.wave:now().front, "South")

  -- 推进过平静期，触发 wave_started；flush 后 assault 阶段挂载
  advance_and_flush(ctx, 0.5)
  lu.assertEquals(#started, 1)
  lu.assertEquals(started[1].number, 1)
  lu.assertEquals(started[1].front, "South")
  lu.assertEquals(started[1].starts_in, 0)
  lu.assertEquals(ctx.wave_director.wave:now().starts_in, 0)

  -- 再推进足够时间，两个敌人都应已生成且 done_spawning 为 true
  advance_and_flush(ctx, 1.5)
  lu.assertEquals(#ctx.root.enemies, 2)
  lu.assertEquals(ctx.root.enemies[1].entity.prefab, "enemy")
  lu.assertEquals(ctx.root.enemies[2].entity.prefab, "enemy")
end

function TestVerticalSlice:test_clearing_wave_advances_to_next_wave()
  local ctx = make_context(self)
  local defeated = {}
  ctx.wave_director.wave_defeated:subscribe(function(w) defeated[#defeated + 1] = w end)

  ctx.game_state:start_game()
  ctx.tree:flush()

  -- 过平静期，flush 后 assault 阶段挂载
  advance_and_flush(ctx, 2)
  -- 等两个敌人都生成且 done_spawning 为 true（spawn_interval 后再等一帧）
  advance_and_flush(ctx, 1.5)
  lu.assertEquals(#ctx.root.enemies, 2)

  -- 清场只推进波次，不再直接判胜；胜利唯一条件是矿点采空。
  for _, enemy in ipairs(ctx.root.enemies) do
    enemy.health:damage(20)
  end
  ctx.tree:flush()

  lu.assertEquals(#defeated, 1)
  lu.assertEquals(defeated[1].number, 1)
  lu.assertEquals(defeated[1].front, "South")
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")
  lu.assertEquals(ctx.wave_director.wave:now().number, 2)
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Playing")
end

function TestVerticalSlice:test_victory_when_resources_are_mined_out()
  local ctx = make_context(self, {
    step = 0.05,
    resources = {
      {
        position = { x = 2.5, y = 0, z = 0 },
        start_resources = 1,
        collect_time = 0.5,
      },
    },
  })

  ctx.game_state:start_game()
  ctx.tree:flush()

  for _ = 1, 40 do
    advance_and_flush(ctx, 0.05)
    if ctx.game_state.mode:now() == "Victory" then
      break
    end
  end

  lu.assertEquals(ctx.game_state.mode:now(), "Victory")
  lu.assertEquals(ctx.game_state.resources_remaining:now(), 0)
  lu.assertEquals(ctx.game_state.money:now(), 101)
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Victory")
end

function TestVerticalSlice:test_game_over_when_core_dies()
  local ctx = make_context(self)

  ctx.game_state:start_game()
  ctx.tree:flush()

  -- 过平静期并等敌人完全生成
  advance_and_flush(ctx, 2)
  advance_and_flush(ctx, 1.5)
  lu.assertEquals(#ctx.root.enemies, 2)

  -- 给足够时间让敌人从 South 移动到 Core 并将其摧毁
  advance_and_flush(ctx, 12)

  lu.assertEquals(ctx.game_state.mode:now(), "GameOver")
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: GameOver")
  lu.assertTrue(ctx.game_state.core.health.hp_fraction:now() <= 0)
end
