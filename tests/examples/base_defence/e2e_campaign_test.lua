-- 05_BaseDefence 收尾端到端：多波次战役、经济节拍与胜负路径。
--
-- 用真实组合根（GameRoot）跑两波完整战役；断言：
--   - 波次推进：wave_started / wave_defeated 依次触发，wave.number 递增；
--   - 经济节拍：平静期采掘加钱，空袭期间暂停；
--   - Victory：矿点全部采空（GameState 判定，不再由清场触发）；
--   - GameOver：战役进行中 Core 死亡。
-- Manual 树 + 0.05s 固定步长，保证无头可复现。

local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local GameTick = require("examples.base_defence.game_tick")
local GameRoot = require("examples.base_defence.game_root")

TestCampaign = {}

function TestCampaign:setUp()
  self.host = require("examples.base_defence.host_mock")
  self.host.eui.nodes = {}
  self.host.eui.order = {}
  self.host.eui.write_count = 0
  self.host.entity.next_id = 1
  self.host.entity.by_id = {}
  self.host.input.reset_frame()
end

function TestCampaign:tearDown()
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

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.05)
  local root = GameRoot.new({
    host = self.host,
    game_tick = game_tick,
    game_state = {
      core_max_hp = opts.core_max_hp or 100,
      start_money = opts.start_money or 100,
      dimensions = opts.dimensions or { x = 40, z = 40 },
    },
    wave_director = {
      lull_duration = opts.lull_duration or 2,
      front_reveal_time = opts.front_reveal_time or 0.5,
      spawn_interval = opts.spawn_interval or 0.2,
      enemy_count = opts.enemy_count or 1,
      spawn_margin = opts.spawn_margin or 2,
      pick_front = opts.pick_front or function() return "South" end,
    },
    enemy = {
      max_hp = opts.enemy_max_hp or 10,
      move_speed = opts.enemy_move_speed or 0,
      stop_distance = opts.enemy_stop_distance or 1.2,
      fire_rate = opts.enemy_fire_rate or 2,
      damage = opts.enemy_damage or 10,
    },
    resources = opts.resources or {
      {
        position = { x = 2.5, y = 0, z = 0 },
        start_resources = 1000,
        collect_time = 1,
      },
    },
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
  }
end

local function tick_and_flush(ctx, seconds)
  ctx.game_tick:tick(seconds)
  ctx.tree:flush()
end

-- 逐 tick 推进，直到 predicate 成立或超过 seconds；返回 predicate 当前值。
local function advance_until(ctx, seconds, predicate)
  local step = ctx.game_tick:default_interval()
  for _ = 1, math.ceil(seconds / step) do
    tick_and_flush(ctx, step)
    if predicate() then
      return true
    end
  end
  return predicate()
end

local function record_events(ctx)
  local started, defeated = {}, {}
  ctx.wave_director.wave_started:subscribe(function(w) started[#started + 1] = w end)
  ctx.wave_director.wave_defeated:subscribe(function(w) defeated[#defeated + 1] = w end)
  return started, defeated
end

function TestCampaign:test_multi_wave_progression_and_economy()
  local ctx = make_context(self, {
    lull_duration = 2,
    spawn_interval = 0.2,
    enemy_count = 2,
    enemy_move_speed = 0,
  })
  local started, defeated = record_events(ctx)
  local start_money = ctx.game_state.start_money or 100

  ctx.game_state:start_game()
  ctx.tree:flush()
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")

  -- 第一波：平静期结束并完成出兵。
  lu.assertTrue(advance_until(ctx, 4, function()
    return #started == 1
  end))
  lu.assertEquals(started[1].number, 1)
  lu.assertEquals(started[1].front, "South")

  lu.assertTrue(advance_until(ctx, 2, function()
    return #ctx.root.enemies == 2
  end))
  lu.assertEquals(ctx.wave_director.wave:now().starts_in, 0)

  -- 空袭期间采掘暂停：再推进 0.5s，金钱不应变化。
  local money_during_assault = ctx.game_state.money:now()
  tick_and_flush(ctx, 0.5)
  lu.assertEquals(ctx.game_state.money:now(), money_during_assault)
  lu.assertAlmostEquals(ctx.game_state.collect_rate:now(), 0, 1e-9)

  -- 清场第一波 → 进入第二波平静期，而不是 Victory。
  ctx.root.enemies[1].health:damage(20)
  ctx.root.enemies[2].health:damage(20)
  ctx.tree:flush()
  -- 等最后一敌的 spawn coroutine 走出 wait_seconds 并置 done_spawning。
  tick_and_flush(ctx, 0.3)
  lu.assertEquals(#defeated, 1)
  lu.assertEquals(defeated[1].number, 1)
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")
  lu.assertEquals(ctx.wave_director.wave:now().number, 2)

  -- 第二波：再次推进到出兵，期间金钱恢复增长。
  lu.assertTrue(advance_until(ctx, 4, function()
    return #started == 2
  end))
  lu.assertEquals(started[2].number, 2)
  lu.assertTrue(ctx.game_state.money:now() > money_during_assault)

  lu.assertTrue(advance_until(ctx, 2, function()
    return #ctx.root.enemies == 4
  end))
  ctx.root.enemies[3].health:damage(20)
  ctx.root.enemies[4].health:damage(20)
  ctx.tree:flush()
  tick_and_flush(ctx, 0.3)

  lu.assertEquals(#defeated, 2)
  lu.assertEquals(defeated[2].number, 2)
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")
  lu.assertEquals(ctx.wave_director.wave:now().number, 3)
  lu.assertTrue(ctx.game_state.money:now() > start_money)
end

function TestCampaign:test_victory_after_two_waves_when_resources_mine_out()
  local ctx = make_context(self, {
    lull_duration = 3,
    spawn_interval = 0.2,
    enemy_count = 1,
    enemy_move_speed = 0,
    resources = {
      {
        position = { x = 2.5, y = 0, z = 0 },
        start_resources = 6,
        collect_time = 1,
      },
    },
  })
  local started, defeated = record_events(ctx)
  local start_money = ctx.game_state.start_money or 100

  ctx.game_state:start_game()
  ctx.tree:flush()

  -- 波 1：出兵 → 清场。
  lu.assertTrue(advance_until(ctx, 5, function()
    return #started == 1
  end))
  lu.assertTrue(advance_until(ctx, 2, function()
    return #ctx.root.enemies >= 1
  end))
  ctx.root.enemies[1].health:damage(20)
  ctx.tree:flush()
  tick_and_flush(ctx, 0.3)
  lu.assertEquals(#defeated, 1)
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")

  -- 波 2：出兵 → 清场；之后在波 3 平静期采空最后矿点。
  lu.assertTrue(advance_until(ctx, 6, function()
    return #started == 2
  end))
  lu.assertTrue(advance_until(ctx, 2, function()
    return #ctx.root.enemies >= 2
  end))
  ctx.root.enemies[2].health:damage(20)
  ctx.tree:flush()
  tick_and_flush(ctx, 0.3)
  lu.assertEquals(#defeated, 2)
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")

  lu.assertTrue(advance_until(ctx, 5, function()
    return ctx.game_state.mode:now() == "Victory"
  end))
  lu.assertEquals(ctx.game_state.resources_remaining:now(), 0)
  lu.assertEquals(ctx.root.resources[1].remaining:now(), 0)
  lu.assertTrue(ctx.game_state.money:now() > start_money)
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Victory")
end

function TestCampaign:test_game_over_when_core_dies_during_campaign()
  local ctx = make_context(self, {
    lull_duration = 2,
    spawn_interval = 0.2,
    enemy_count = 1,
    enemy_move_speed = 0,
    core_max_hp = 30,
  })
  local started = record_events(ctx)

  ctx.game_state:start_game()
  ctx.tree:flush()

  lu.assertTrue(advance_until(ctx, 4, function()
    return #started == 1
  end))
  lu.assertTrue(advance_until(ctx, 2, function()
    return #ctx.root.enemies >= 1
  end))
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")

  -- 战役进行中 Core 被摧毁：立即进入 GameOver，波次模拟随之冻结。
  ctx.game_state.core.health:damage(1000)
  ctx.tree:flush()
  lu.assertEquals(ctx.game_state.mode:now(), "GameOver")
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: GameOver")

  local frozen_wave = ctx.wave_director.wave:now().number
  tick_and_flush(ctx, 2)
  lu.assertEquals(ctx.wave_director.wave:now().number, frozen_wave)
end
