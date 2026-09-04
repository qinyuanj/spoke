-- 05_BaseDefence 完整组合端到端测试。
--
-- 验收路径：使用 GameRootFull 跑「放置 relay → 采钱 → 一波敌人 → 清场」
-- 的最小闭环，验证 Pool / BoardInteractions / 波次变体键在真实组合中协同工作。

local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local GameTick = require("examples.base_defence.game_tick")
local GameRootFull = require("examples.base_defence.game_root_full")
local host = require("examples.base_defence.host_mock")
local fixtures = require("tests.examples.base_defence.fixtures")

TestFullGame = {}

function TestFullGame:setUp()
  self.host = host
  fixtures.reset_host()
end

function TestFullGame:tearDown()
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
    host = self.host,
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

local function tick_and_flush(ctx)
  ctx.game_tick:tick(ctx.game_tick:default_interval())
  ctx.tree:flush()
end

local function advance_and_flush(ctx, seconds)
  ctx.game_tick:advance(seconds)
  ctx.tree:flush()
end

local function place_at(ctx, spec, pos)
  ctx.interactions.placing:set(spec)
  ctx.tree:flush()
  host.input.set_mouse_world_point(pos)
  tick_and_flush(ctx)
  tick_and_flush(ctx)
  host.input.click_left(pos)
  tick_and_flush(ctx)
end

local function tick_for(ctx, seconds)
  local step = ctx.game_tick:default_interval()
  for _ = 1, math.ceil(seconds / step) do
    tick_and_flush(ctx)
  end
end

function TestFullGame:test_place_relay_harvest_and_defend_wave()
  local ctx = make_context(self, {
    start_money = 150,
    lull_duration = 3,
    front_reveal_time = 1,
    spawn_interval = 0.1,
    enemy_count = 1,
    enemy = { max_hp = 10, move_speed = 0, damage = 1 },
    waves = {
      { enemy = { prefab = "small" } },
    },
    resources = {
      { position = { x = 3, y = 0, z = 0 }, start_resources = 10, collect_time = 0.5 },
    },
  })

  ctx.game_state:start_game()
  ctx.tree:flush()

  -- 1. 放置 relay 扩展电网。
  place_at(ctx, ctx.specs.relay, { x = -2, y = 0, z = 0 })
  lu.assertEquals(ctx.game_state.money:now(), 100)

  local relay_count = 0
  for _, e in pairs(host.entity.by_id) do
    if e:is_active() and e.prefab == "relay" then
      relay_count = relay_count + 1
    end
  end
  lu.assertEquals(relay_count, 1)

  -- 2. 平静期采钱（逐 tick 推进，让采集协程有充分时间运行）。
  tick_for(ctx, 3.5)
  lu.assertTrue(ctx.game_state.money:now() > 100)

  -- 3. 敌人已生成，prefab 为 small。
  lu.assertEquals(#ctx.root.enemies, 1)
  lu.assertEquals(ctx.root.enemies[1].entity.prefab, "small")

  -- 4. 清场后进入下一波，游戏仍在 Playing。
  ctx.root.enemies[1].health:damage(20)
  tick_for(ctx, 1)
  lu.assertEquals(ctx.game_state.mode:now(), "Playing")
  lu.assertEquals(ctx.wave_director.wave:now().number, 2)
end

function TestFullGame:test_victory_after_harvesting_out()
  local ctx = make_context(self, {
    start_money = 100,
    lull_duration = 3,
    spawn_interval = 0.1,
    enemy_count = 1,
    enemy = { max_hp = 10, move_speed = 0 },
    resources = {
      { position = { x = 3, y = 0, z = 0 }, start_resources = 4, collect_time = 0.5 },
    },
  })

  ctx.game_state:start_game()
  ctx.tree:flush()

  -- 在平静期把矿点采空。
  for _ = 1, 120 do
    tick_and_flush(ctx)
    if ctx.game_state.mode:now() == "Victory" then
      break
    end
  end

  lu.assertEquals(ctx.game_state.mode:now(), "Victory")
  lu.assertEquals(ctx.game_state.resources_remaining:now(), 0)
end
