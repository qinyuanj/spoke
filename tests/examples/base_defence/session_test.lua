-- Session（Restart 宿主等价物）测试。
--
-- 上游 GameState.Restart() = 拆树 → 重载场景。蛋仔宿主没有场景重载，因此
-- session.lua 用 tree:dispose() + host:reset_scene() + 重建 GameRoot/SpokeTree
-- 表达同一语义。这里分别从 GameOver 与 Victory 两种终局重开，断言新树回到
-- Pregame 且场景/实体/EUI 全部重建。

local lu = require("luaunit")
local GameTick = require("examples.base_defence.game_tick")
local Session = require("examples.base_defence.session")

TestSession = {}

function TestSession:setUp()
  self.host = require("examples.base_defence.host_mock")
  self.host.eui.nodes = {}
  self.host.eui.order = {}
  self.host.eui.write_count = 0
  self.host.entity.next_id = 1
  self.host.entity.by_id = {}
  self.host.input.reset_frame()
end

function TestSession:tearDown()
  if self.session then
    self.session:dispose()
    self.session = nil
  end
  self.host.eui.nodes = {}
  self.host.eui.order = {}
  self.host.eui.write_count = 0
  self.host.entity.next_id = 1
  self.host.entity.by_id = {}
end

local function make_session(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.05)
  local session = Session.spawn_manual({
    host = self.host,
    game_tick = game_tick,
    game_state = {
      core_max_hp = opts.core_max_hp or 30,
      start_money = opts.start_money or 100,
      dimensions = { x = 40, z = 40 },
    },
    wave_director = {
      lull_duration = opts.lull_duration or 2,
      front_reveal_time = opts.front_reveal_time or 1,
      spawn_interval = opts.spawn_interval or 0.2,
      enemy_count = opts.enemy_count or 1,
      spawn_margin = opts.spawn_margin or 2,
      pick_front = function() return "South" end,
    },
    enemy = {
      max_hp = 10,
      move_speed = opts.enemy_move_speed or 0,
      stop_distance = 1.2,
      fire_rate = 2,
      damage = 10,
    },
    resources = opts.resources or {
      {
        position = { x = 2.5, y = 0, z = 0 },
        start_resources = 100,
        collect_time = 1,
      },
    },
  })
  self.session = session
  return session, game_tick
end

local function advance_until(session, tick, seconds, predicate)
  local step = tick:default_interval()
  for _ = 1, math.ceil(seconds / step) do
    tick:tick(step)
    session.tree:flush()
    if predicate() then
      return true
    end
  end
  return predicate()
end

function TestSession:test_spawns_a_pregame_session()
  local session = make_session(self)

  lu.assertEquals(session.game_state.mode:now(), "Pregame")
  lu.assertEquals(session.game_state.money:now(), 0)
  lu.assertEquals(session.game_state.resources_remaining:now(), 1)
  lu.assertEquals(session.wave_director.wave:now().number, 1)
  lu.assertNotNil(self.host.eui.nodes["hud/mode"])
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Pregame")
end

function TestSession:test_restart_after_game_over_rebuilds_tree()
  local session, tick = make_session(self)
  session:start_game()

  -- 直接摧毁 Core，走到 GameOver 终局。
  session.game_state.core.health:damage(1000)
  session.tree:flush()
  lu.assertEquals(session.game_state.mode:now(), "GameOver")

  local old_tree = session.tree
  local old_game_state = session.game_state
  local old_core = session.game_state.core.entity

  session:restart()

  lu.assertIsTrue(old_tree.is_detached)
  lu.assertNotIs(session.tree, old_tree)
  lu.assertNotIs(session.game_state, old_game_state)
  lu.assertEquals(session.game_state.mode:now(), "Pregame")
  lu.assertEquals(session.game_state.money:now(), 0)
  lu.assertEquals(session.game_state.resources_remaining:now(), 1)
  lu.assertEquals(session.wave_director.wave:now().number, 1)
  lu.assertNotNil(self.host.eui.nodes["hud/mode"])
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Pregame")
  lu.assertNotNil(session.game_state.core.entity)
  -- host:reset_scene() 后实体 id 从头分配；断言旧实体对象已不在场景表里。
  lu.assertNotIs(self.host.entity.by_id[old_core.id], old_core)

  -- 重开后的新树可再次从 Pregame 进入 Playing（资源 > 0，不会立即 Victory）。
  session:start_game()
  lu.assertEquals(session.game_state.mode:now(), "Playing")
  lu.assertEquals(session.game_state.money:now(), 100)
end

function TestSession:test_restart_after_victory_rebuilds_tree()
  local session, tick = make_session(self, {
    lull_duration = 3,
    resources = {
      {
        position = { x = 2.5, y = 0, z = 0 },
        start_resources = 1,
        collect_time = 0.5,
      },
    },
  })
  session:start_game()

  lu.assertTrue(advance_until(session, tick, 4, function()
    return session.game_state.mode:now() == "Victory"
  end))
  lu.assertEquals(session.game_state.resources_remaining:now(), 0)

  local old_tree = session.tree
  session:restart()

  lu.assertIsTrue(old_tree.is_detached)
  lu.assertNotIs(session.tree, old_tree)
  lu.assertEquals(session.game_state.mode:now(), "Pregame")
  lu.assertEquals(session.game_state.resources_remaining:now(), 1)
  lu.assertEquals(session.root.resources[1].remaining:now(), 1)
  lu.assertEquals(self.host.eui.nodes["hud/mode"].text, "Mode: Pregame")
end
