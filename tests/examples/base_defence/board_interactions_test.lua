-- BoardInteractions 模块测试（含集成验收）。
local lu = require("luaunit")
local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local Effect = spoke.Effect
local LambdaEpoch = spoke.LambdaEpoch
local SpokeTree = spoke.SpokeTree
local GameTick = require("examples.base_defence.game_tick")
local host = require("examples.base_defence.host_mock")
local GameState = require("examples.base_defence.game_state")
local Core = require("examples.base_defence.core")
local Pool = require("examples.base_defence.pool")
local InputSignals = require("examples.base_defence.input_signals")
local BoardInteractions = require("examples.base_defence.board_interactions")

TestBoardInteractions = {}

function TestBoardInteractions:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
  host.input.set_mouse_world_point(nil)
end

function TestBoardInteractions:tearDown()
  if self.tree then
    self.tree:dispose()
    self.tree = nil
  end
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
  host.input.set_mouse_world_point(nil)
end

local function make_turret_spec()
  return {
    key = "turret",
    prefab = "turret",
    cost = 50,
    radius = 1,
    coverage = "Turret",
    create = function(ctx)
      return LambdaEpoch.new("TestTurret", function() end)
    end,
  }
end

local function make_assembly(self)
  local game_tick = GameTick.new(0.05)
  local root = Epoch.extend("BoardInteractionsTestRoot", {
    constructor = function(rself, config)
      rself.host = config.host
      rself.game_tick = config.game_tick
    end,

    init = function(rself, s)
      s:call(Effect.new("BoardInteractionsTestRoot.Composition", function(ss)
        local game_state = ss:call(GameState.new({
          host = rself.host,
          game_tick = rself.game_tick,
          core = "external",
          start_money = 100,
          core_position = { x = 0, y = 0, z = 0 },
          dimensions = { x = 40, z = 40 },
        }))
        rself.game_state = game_state
        -- 本测试不采掘资源；保留一个矿点计数，避免 GameState 在进入
        -- Playing 时立即判定 Victory（allMined == 0）。
        game_state.resources_remaining:set(1)

        local core_entity = rself.host.entity.spawn("Core", { x = 0, y = 0, z = 0 })
        local core = ss:call(Core.new({
          host = rself.host,
          entity = core_entity,
          max_hp = 50,
          provide_range = 5,
          power_zone = game_state.power_zone,
          ground_zone = game_state.ground_zone,
          game_tick = rself.game_tick,
        }))
        game_state.core = core
        rself.core = core

        local pool = ss:call(Pool.new({ host = rself.host }))
        rself.pool = pool

        local input_signals = ss:call(InputSignals.new({
          host = rself.host,
          game_tick = rself.game_tick,
        }))
        rself.input_signals = input_signals

        local board = ss:call(BoardInteractions.new({
          host = rself.host,
          game_state = game_state,
          input_signals = input_signals,
          pool = pool,
        }))
        rself.board = board
      end))
    end,
  }).new({ host = host, game_tick = game_tick })

  local tree = SpokeTree.spawn_manual(root)
  tree:flush()
  self.tree = tree

  return {
    root = root,
    tree = tree,
    game_tick = game_tick,
    game_state = root.game_state,
    core = root.core,
    pool = root.pool,
    input_signals = root.input_signals,
    board = root.board,
  }
end

function TestBoardInteractions:test_requires_game_state_input_signals_pool()
  lu.assertError(function()
    BoardInteractions.new({ host = host })
  end)
end

function TestBoardInteractions:test_requires_zones_on_game_state()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  lu.assertError(function()
    BoardInteractions.new({
      host = host,
      game_state = gs,
      input_signals = { view = { mouse_point = {} } },
      pool = {},
    })
  end)
  tree:dispose()
end

function TestBoardInteractions:test_states_exposed()
  local ctx = make_assembly(self)

  lu.assertNotNil(ctx.board.placing)
  lu.assertNotNil(ctx.board.hovering)
  lu.assertNotNil(ctx.board.placement_valid)
  lu.assertNil(ctx.board.placing:now())
  lu.assertNil(ctx.board.hovering:now())
  lu.assertFalse(ctx.board.placement_valid:now())
end

function TestBoardInteractions:test_valid_placement_spawns_and_deducts_money()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  local item = make_turret_spec()
  ctx.board.placing:set(item)
  ctx.tree:flush()

  -- 在 Core 旁（电力覆盖内、不与 Core footprint 重叠）。
  host.input.set_mouse_world_point({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertTrue(ctx.board.placement_valid:now())
  lu.assertEquals(ctx.game_state.money:now(), 100)

  host.input.click_left({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertEquals(ctx.game_state.money:now(), 50)
  lu.assertNil(ctx.board.placing:now())
  lu.assertEquals(ctx.pool:idle_count("turret"), 0)

  -- 确认有活跃实体被 spawn 出来。
  local active_count = 0
  for _, e in pairs(host.entity.by_id) do
    if e:is_active() and e.prefab == "turret" then
      active_count = active_count + 1
    end
  end
  lu.assertEquals(active_count, 1)
end

function TestBoardInteractions:test_invalid_placement_no_power_does_not_spawn()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  local item = make_turret_spec()
  ctx.board.placing:set(item)
  ctx.tree:flush()

  -- 远离 Core，无电力覆盖。
  host.input.set_mouse_world_point({ x = 6, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertFalse(ctx.board.placement_valid:now())

  host.input.click_left({ x = 6, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertEquals(ctx.game_state.money:now(), 100)
  lu.assertEquals(ctx.pool:idle_count("turret"), 0)
end

function TestBoardInteractions:test_invalid_placement_overlap_does_not_spawn()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  local item = make_turret_spec()
  ctx.board.placing:set(item)
  ctx.tree:flush()

  -- 与 Core footprint 重叠（Core footprint 半径 0.6，turret 半径 1）。
  host.input.set_mouse_world_point({ x = 0, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertFalse(ctx.board.placement_valid:now())

  host.input.click_left({ x = 0, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertEquals(ctx.game_state.money:now(), 100)
  lu.assertEquals(ctx.pool:idle_count("turret"), 0)
end

function TestBoardInteractions:test_right_click_cancels_placement()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  local item = make_turret_spec()
  ctx.board.placing:set(item)
  ctx.tree:flush()

  host.input.click_right({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertNil(ctx.board.placing:now())
  lu.assertEquals(ctx.game_state.money:now(), 100)
end

function TestBoardInteractions:test_hovering_core_and_out_of_bounds()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  host.input.set_mouse_world_point({ x = 0, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertIs(ctx.board.hovering:now(), ctx.core)

  host.input.set_mouse_world_point({ x = 100, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertNil(ctx.board.hovering:now())
end

function TestBoardInteractions:test_hover_renders_unit_ring_and_power_coverage()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  host.input.set_mouse_world_point({ x = 0, y = 0, z = 0 })
  -- 第一帧发布 hovering 并挂上显示 sensor；第二帧让 zone 把 sensor overlaps
  -- 算出来（CollisionWorld 与上游一致：sensor 加入后下一 tick 才发布）。
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  lu.assertIs(ctx.board.hovering:now(), ctx.core)

  local ring = host.eui.nodes["board/hover_ring"]
  lu.assertNotNil(ring)
  lu.assertTrue(ring.visible)
  lu.assertEquals(ring.shape.type, "ring")
  lu.assertAlmostEquals(ring.shape.radius, 0.9, 1e-9)
  lu.assertEquals(ring.color, { r = 0, g = 1, b = 1, a = 1 })

  local coverage = host.eui.nodes["board/hover_coverage_2"]
  lu.assertNotNil(coverage)
  lu.assertTrue(coverage.visible)
  lu.assertEquals(coverage.shape.type, "ring")
  lu.assertEquals(coverage.shape.radius, 5)
end

function TestBoardInteractions:test_placement_renders_power_and_coloured_footprint()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  local item = make_turret_spec()
  ctx.board.placing:set(item)
  ctx.tree:flush()

  host.input.set_mouse_world_point({ x = 2, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  local footprint = host.eui.nodes["board/placement_footprint"]
  lu.assertNotNil(footprint)
  lu.assertTrue(footprint.visible)
  lu.assertEquals(footprint.shape.type, "ring")
  lu.assertEquals(footprint.shape.center.x, 2)
  lu.assertEquals(footprint.shape.radius, 1)
  lu.assertEquals(footprint.color, { r = 0, g = 1, b = 0, a = 1 })

  local power = host.eui.nodes["board/placement_power_2"]
  lu.assertNotNil(power)
  lu.assertEquals(power.shape.type, "ring")
  lu.assertEquals(power.shape.radius, 5)
end

function TestBoardInteractions:test_placement_footprint_turns_red_when_invalid()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  local item = make_turret_spec()
  ctx.board.placing:set(item)
  ctx.tree:flush()

  host.input.set_mouse_world_point({ x = 6, y = 0, z = 0 })
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()
  ctx.game_tick:tick(0.05)
  ctx.tree:flush()

  local footprint = host.eui.nodes["board/placement_footprint"]
  lu.assertNotNil(footprint)
  lu.assertEquals(footprint.shape.center.x, 6)
  lu.assertEquals(footprint.color, { r = 1, g = 0, b = 0, a = 1 })
end

function TestBoardInteractions:test_leaving_playing_clears_placing()
  local ctx = make_assembly(self)
  ctx.game_state:start_game()
  ctx.tree:flush()

  local item = make_turret_spec()
  ctx.board.placing:set(item)
  ctx.tree:flush()
  lu.assertEquals(ctx.board.placing:now(), item)

  ctx.game_state.mode:set("Pregame")
  ctx.tree:flush()

  lu.assertNil(ctx.board.placing:now())
end
