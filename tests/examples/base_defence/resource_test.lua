-- Resource 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local State = spoke.State
local host = require("examples.base_defence.host_mock")
local Resource = require("examples.base_defence.resource")
local CollisionWorld = require("examples.base_defence.collision")
local GameTick = require("examples.base_defence.game_tick")

TestResource = {}

function TestResource:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
end

function TestResource:tearDown()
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

local function make_game_state()
  return {
    money = State.new(0),
    collect_rate = State.new(0),
    resources_remaining = State.new(0),
  }
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = GameTick.new(opts.step or 0.05)
  local entity = host.entity.spawn("resource", opts.position or { x = 0, y = 0, z = 0 })

  local power_state
  if opts.power_state then
    power_state = opts.power_state
  elseif opts.power ~= false then
    power_state = State.new(true)
  end
  local power = power_state and { has_power = power_state } or nil

  local director_wave = opts.director_wave or State.new({ starts_in = 1 })
  local director = { wave = director_wave }

  local game_state = opts.game_state or make_game_state()

  local resource = Resource.new({
    host = host,
    entity = entity,
    radius = opts.radius or 0.6,
    collect_time = opts.collect_time or 2,
    start_resources = opts.start_resources or 20,
    power = power,
    ground_zone = opts.ground_zone,
    game_state = game_state,
    director = director,
    game_tick = game_tick,
    pool = opts.pool,
  })
  local tree = SpokeTree.spawn_manual(resource)
  tree:flush()
  self.tree = tree
  return {
    tree = tree,
    game_tick = game_tick,
    entity = entity,
    resource = resource,
    game_state = game_state,
    power_state = power_state,
    director_wave = director_wave,
  }
end

function TestResource:test_initial_resources_remaining_increments()
  local ctx = make_context(self)
  lu.assertEquals(ctx.game_state.resources_remaining:now(), 1)
end

function TestResource:test_harvest_rhythm_money_remaining_and_rate()
  local ctx = make_context(self, {
    start_resources = 4,
    collect_time = 2,
    step = 0.5,
  })

  lu.assertAlmostEquals(ctx.game_state.collect_rate:now(), 0.5, 1e-9)

  ctx.game_tick:advance(2)
  lu.assertEquals(ctx.game_state.money:now(), 1)
  lu.assertEquals(ctx.resource.remaining:now(), 3)

  ctx.game_tick:advance(2)
  lu.assertEquals(ctx.game_state.money:now(), 2)
  lu.assertEquals(ctx.resource.remaining:now(), 2)
end

function TestResource:test_assaulting_pauses_harvest_and_rate_zero()
  local ctx = make_context(self, {
    start_resources = 4,
    collect_time = 2,
    step = 0.5,
  })

  lu.assertAlmostEquals(ctx.game_state.collect_rate:now(), 0.5, 1e-9)

  ctx.director_wave:set({ starts_in = 0 })
  ctx.tree:flush()

  lu.assertAlmostEquals(ctx.game_state.collect_rate:now(), 0, 1e-9)

  ctx.game_tick:advance(2)
  lu.assertEquals(ctx.game_state.money:now(), 0)
  lu.assertEquals(ctx.resource.remaining:now(), 4)
end

function TestResource:test_power_loss_pauses_harvest_and_rate_zero()
  local power_state = State.new(true)
  local ctx = make_context(self, {
    power_state = power_state,
    start_resources = 4,
    collect_time = 2,
    step = 0.5,
  })

  lu.assertAlmostEquals(ctx.game_state.collect_rate:now(), 0.5, 1e-9)

  power_state:set(false)
  ctx.tree:flush()

  lu.assertAlmostEquals(ctx.game_state.collect_rate:now(), 0, 1e-9)

  ctx.game_tick:advance(2)
  lu.assertEquals(ctx.game_state.money:now(), 0)
  lu.assertEquals(ctx.resource.remaining:now(), 4)
end

function TestResource:test_depleted_entity_destroyed_and_counts_zero()
  local ctx = make_context(self, {
    start_resources = 2,
    collect_time = 1,
    step = 0.5,
  })
  local id = ctx.entity.id
  lu.assertNotNil(host.entity.by_id[id])

  ctx.game_tick:advance(1)
  lu.assertEquals(ctx.resource.remaining:now(), 1)

  ctx.game_tick:advance(1)
  lu.assertEquals(ctx.resource.remaining:now(), 0)
  ctx.tree:flush()

  lu.assertNil(host.entity.by_id[id])
  lu.assertEquals(ctx.game_state.resources_remaining:now(), 0)
  lu.assertAlmostEquals(ctx.game_state.collect_rate:now(), 0, 1e-9)
end

function TestResource:test_hp_bar_fraction_visibility()
  local ctx = make_context(self, {
    start_resources = 4,
    collect_time = 1,
    step = 0.5,
  })
  local path = "resource_" .. ctx.entity.id .. "_hp"
  local node = host.eui.nodes[path]
  lu.assertNotNil(node)

  -- 满资源时隐藏。
  lu.assertFalse(node.visible)

  ctx.game_tick:advance(1)
  lu.assertEquals(ctx.resource.remaining:now(), 3)
  ctx.tree:flush()
  lu.assertTrue(node.visible)
  lu.assertEquals(node.text, "75%")

  ctx.game_tick:advance(3)
  ctx.tree:flush()
  lu.assertEquals(ctx.resource.remaining:now(), 0)
  lu.assertFalse(node.visible)
end

function TestResource:test_hover_info_shows_remaining_then_depleted()
  local ctx = make_context(self, {
    start_resources = 2,
    collect_time = 1,
    step = 0.5,
  })

  local info = ctx.resource.hover_info:now()
  lu.assertStrContains(info.description, "RESOURCE")
  lu.assertStrContains(info.description, "2 remaining")
  lu.assertEquals(info.coverage, "None")

  ctx.game_tick:advance(2)
  ctx.tree:flush()

  info = ctx.resource.hover_info:now()
  lu.assertStrContains(info.description, "Depleted")
  lu.assertFalse(info.description:find("remaining") ~= nil)
end

function TestResource:test_ground_zone_footprint_registered()
  local zone = CollisionWorld.new()
  local ctx = make_context(self, {
    ground_zone = zone,
    position = { x = 3, y = 0, z = 3 },
    radius = 0.6,
  })

  zone:tick()
  local hits = zone:query({ center = { x = 3, y = 0, z = 3 }, radius = 0.5 })
  lu.assertEquals(#hits, 1)
  lu.assertEquals(hits[1].owner, ctx.resource)
end
