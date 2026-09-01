-- Relay 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local host = require("examples.base_defence.host_mock")
local CollisionWorld = require("examples.base_defence.collision")
local GameTick = require("examples.base_defence.game_tick")

-- 避免其他测试加载的模块缓存干扰本切片。
package.loaded["examples.base_defence.building"] = nil
package.loaded["examples.base_defence.power_node"] = nil
package.loaded["examples.base_defence.relay"] = nil
local Building = require("examples.base_defence.building")
local PowerNode = require("examples.base_defence.power_node")
local Relay = require("examples.base_defence.relay")

TestRelay = {}

local STEP = 0.05
local DEBOUNCE = 0.15

function TestRelay:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
  Building._all = {}
  self.trees = {}
end

function TestRelay:tearDown()
  for _, tree in ipairs(self.trees) do
    tree:dispose()
  end
  self.trees = {}
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  Building._all = {}
end

local function flush_all(self)
  for _, tree in ipairs(self.trees) do
    tree:flush()
  end
end

local function step_and_flush(self, game_tick, seconds)
  game_tick:advance(seconds or STEP)
  flush_all(self)
end

local function settle_and_flush(self, game_tick)
  -- 多跑一个 STEP，避免浮点误差导致 coroutine 在 deadline 边界不恢复。
  game_tick:advance(DEBOUNCE + STEP)
  flush_all(self)
end

local function make_context(self, opts)
  opts = opts or {}
  local game_tick = opts.game_tick or GameTick.new(opts.step or STEP)
  local power_zone = opts.power_zone or CollisionWorld.new()
  if not opts.no_tick_listener then
    game_tick:listen(function(dt)
      power_zone:tick()
    end)
  end

  local entity = host.entity.spawn("relay", opts.position or { x = 0, y = 0, z = 0 })
  local relay = Relay.new({
    host = host,
    entity = entity,
    max_hp = opts.max_hp or 10,
    display_name = opts.display_name or "Relay",
    provide_range = opts.provide_range,
    receive_range = opts.receive_range,
    power_zone = power_zone,
    ground_zone = opts.ground_zone,
    game_tick = game_tick,
  })
  local tree = SpokeTree.spawn_manual(relay)
  tree:flush()
  self.trees[#self.trees + 1] = tree

  return {
    tree = tree,
    game_tick = game_tick,
    entity = entity,
    relay = relay,
    power_zone = power_zone,
  }
end

local function spawn_power_node(self, opts)
  opts = opts or {}
  local node = PowerNode.new({
    is_root = opts.is_root or false,
    receive_range = opts.receive_range or 0.1,
    provide_range = opts.provide_range or 0,
    position = opts.position or { x = 0, y = 0, z = 0 },
    power_zone = opts.power_zone,
    game_tick = opts.game_tick,
  })
  local tree = SpokeTree.spawn_manual(node)
  tree:flush()
  self.trees[#self.trees + 1] = tree
  return node, tree
end

function TestRelay:test_relays_power_from_root_to_leaf()
  local game_tick = GameTick.new(STEP)
  local power_zone = CollisionWorld.new()
  game_tick:listen(function(dt)
    power_zone:tick()
  end)

  local root = spawn_power_node(self, {
    is_root = true,
    provide_range = 4,
    position = { x = 0, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })

  local ctx = make_context(self, {
    game_tick = game_tick,
    power_zone = power_zone,
    position = { x = 4, y = 0, z = 0 },
    provide_range = 4,
    no_tick_listener = true,
  })

  local leaf = spawn_power_node(self, {
    provide_range = 0,
    position = { x = 8, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })

  step_and_flush(self, game_tick, STEP)
  lu.assertIs(ctx.relay.power_node.parent:now(), root)

  settle_and_flush(self, game_tick)
  lu.assertTrue(ctx.relay.power_node.has_power:now())

  -- Relay 得电后才注册 provider collider；再 tick 一次让 leaf 发现它。
  step_and_flush(self, game_tick, STEP)
  lu.assertIs(leaf.parent:now(), ctx.relay.power_node)

  settle_and_flush(self, game_tick)
  lu.assertTrue(leaf.has_power:now())
end

function TestRelay:test_disabled_relay_cuts_leaf_power_after_debounce()
  local game_tick = GameTick.new(STEP)
  local power_zone = CollisionWorld.new()
  game_tick:listen(function(dt)
    power_zone:tick()
  end)

  local root = spawn_power_node(self, {
    is_root = true,
    provide_range = 4,
    position = { x = 0, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })

  local ctx = make_context(self, {
    game_tick = game_tick,
    power_zone = power_zone,
    position = { x = 4, y = 0, z = 0 },
    provide_range = 4,
    no_tick_listener = true,
  })

  local leaf = spawn_power_node(self, {
    provide_range = 0,
    position = { x = 8, y = 0, z = 0 },
    power_zone = power_zone,
    game_tick = game_tick,
  })

  step_and_flush(self, game_tick, STEP)
  lu.assertIs(ctx.relay.power_node.parent:now(), root)

  settle_and_flush(self, game_tick)
  lu.assertTrue(ctx.relay.power_node.has_power:now())

  step_and_flush(self, game_tick, STEP)
  lu.assertIs(leaf.parent:now(), ctx.relay.power_node)

  settle_and_flush(self, game_tick)
  lu.assertTrue(leaf.has_power:now())

  ctx.relay.is_enabled:set(false)
  step_and_flush(self, game_tick, STEP)

  lu.assertNil(leaf.parent:now())
  lu.assertTrue(leaf.has_power:now()) -- 仍在 debounce 中

  settle_and_flush(self, game_tick)
  lu.assertFalse(leaf.has_power:now())
end

function TestRelay:test_hover_info()
  local ctx = make_context(self, { display_name = "Relay" })
  local info = ctx.relay.hover_info:now()

  lu.assertStrContains(info.description, "RELAY")
  lu.assertStrContains(info.description, "Extends the power grid")
  lu.assertEquals(info.coverage, "Power")
  lu.assertIs(info.power_node, ctx.relay.power_node)
end

function TestRelay:test_building_composed_and_footprint_owner_is_relay()
  local zone = CollisionWorld.new()
  local ctx = make_context(self, {
    ground_zone = zone,
    position = { x = 5, y = 0, z = 5 },
  })

  lu.assertNotNil(ctx.relay.building)
  lu.assertNotNil(ctx.relay.health)
  lu.assertIs(ctx.relay.health, ctx.relay.building.health)

  zone:tick()
  local hits = zone:query({ center = { x = 5, y = 0, z = 5 }, radius = 1 })
  lu.assertEquals(#hits, 1)
  lu.assertIs(hits[1].owner, ctx.relay)
end
