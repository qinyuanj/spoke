-- game_state 状态机测试
local lu = require("luaunit")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local GameTick = require("examples.base_defence.game_tick")
local CollisionWorld = require("examples.base_defence.collision")

-- health.lua 由并行的另一个 ticket 实现；本测试只依赖 Health.attach 的固定 seam，
-- 因此先注入一个最小 stub，让 game_state 模块可以加载并运行。
local function make_health_stub()
  local State = require("src.spoke.reactive.state")
  local Trigger = require("src.spoke.reactive.trigger")

  local HealthStub = {}
  function HealthStub.attach(s, opts)
    local max_hp = opts and opts.max_hp or 10
    local accumulated = 0
    local hp_fraction = State.new(1)
    local is_alive = State.new(true)
    local damaged = Trigger.new()

    local h = {
      hp_fraction = hp_fraction,
      is_alive = is_alive,
      damaged = damaged,
    }

    function h:damage(amount)
      if not is_alive:now() then
        return
      end
      amount = math.max(0, amount or 0)
      accumulated = accumulated + amount
      if accumulated >= max_hp then
        accumulated = max_hp
      end
      hp_fraction:set(1 - accumulated / max_hp)
      if accumulated >= max_hp then
        is_alive:set(false)
      end
      damaged:invoke(amount)
    end

    function h:repair(amount)
      if not is_alive:now() then
        return
      end
      amount = math.max(0, amount or 0)
      accumulated = math.max(0, accumulated - amount)
      hp_fraction:set(1 - accumulated / max_hp)
    end

    s:on_cleanup(function()
      accumulated = 0
      hp_fraction:set(1)
      is_alive:set(true)
    end)

    return h
  end

  return HealthStub
end

-- 只在 health.lua 尚未由并行 ticket 提供时才注入 stub；
-- 若已存在则使用真实实现，避免覆盖其他模块的加载。
local original_loaded = package.loaded["examples.base_defence.health"]
package.loaded["examples.base_defence.health"] = nil
local ok, health_module = pcall(require, "examples.base_defence.health")
if not ok then
  health_module = make_health_stub()
end
package.loaded["examples.base_defence.health"] = health_module
local GameState = require("examples.base_defence.game_state")

TestGameState = {}

function TestGameState.test_initial_mode_is_pregame()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  lu.assertEquals(gs.mode:now(), "Pregame")
  tree:dispose()
end

function TestGameState.test_mode_is_state_with_signal_interface()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  gs.resources_remaining:set(1)
  local seen
  gs.mode:subscribe(function(v)
    seen = v
  end)
  gs:start_game()
  tree:flush()
  lu.assertEquals(seen, "Playing")
  tree:dispose()
end

function TestGameState.test_start_game_sets_mode_playing()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  gs.resources_remaining:set(1)
  gs:start_game()
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Playing")
  tree:dispose()
end

function TestGameState.test_money_resets_to_start_money_on_entering_playing()
  local gs = GameState.new({ start_money = 250 })
  local tree = SpokeTree.spawn_manual(gs)
  lu.assertEquals(gs.money:now(), 0)
  gs.resources_remaining:set(1)
  gs:start_game()
  tree:flush()
  lu.assertEquals(gs.money:now(), 250)
  tree:dispose()
end

function TestGameState.test_money_resets_each_time_playing_is_reentered()
  local gs = GameState.new({ start_money = 100 })
  local tree = SpokeTree.spawn_manual(gs)
  gs.resources_remaining:set(1)
  gs:start_game()
  tree:flush()
  gs.money:set(0)
  tree:flush()
  lu.assertEquals(gs.money:now(), 0)

  -- 手动切回 Pregame 再进入 Playing，金币应再次被重置
  gs.mode:set("Pregame")
  tree:flush()
  gs:start_game()
  tree:flush()
  lu.assertEquals(gs.money:now(), 100)
  tree:dispose()
end

function TestGameState.test_core_dead_while_playing_triggers_game_over()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  gs.resources_remaining:set(1)
  gs:start_game()
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Playing")

  gs.core.health.is_alive:set(false)
  tree:flush()
  lu.assertEquals(gs.mode:now(), "GameOver")
  tree:dispose()
end

function TestGameState.test_core_dead_in_pregame_does_not_change_mode()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  gs.core.health.is_alive:set(false)
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Pregame")
  tree:dispose()
end

function TestGameState.test_collect_rate_starts_at_zero()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  lu.assertEquals(gs.collect_rate:now(), 0)
  tree:dispose()
end

function TestGameState.test_level_bounds_over_xz_plane()
  local gs = GameState.new({
    core_position = { x = 10, y = 1, z = -10 },
    dimensions = { x = 20, z = 40 },
  })
  local tree = SpokeTree.spawn_manual(gs)
  local bounds = gs:level_bounds()
  lu.assertEquals(bounds.min.x, 0)
  lu.assertEquals(bounds.max.x, 20)
  lu.assertEquals(bounds.min.z, -30)
  lu.assertEquals(bounds.max.z, 10)
  lu.assertEquals(bounds.center.x, 10)
  lu.assertEquals(bounds.center.z, -10)
  tree:dispose()
end

function TestGameState.test_core_entity_spawned_at_config_position()
  local gs = GameState.new({
    core_position = { x = 5, y = 0.5, z = -5 },
  })
  local tree = SpokeTree.spawn_manual(gs)
  local p = gs.core.entity:get_position()
  lu.assertEquals(p.x, 5)
  lu.assertEquals(p.y, 0.5)
  lu.assertEquals(p.z, -5)
  lu.assertEquals(gs.core.entity.prefab, "Core")
  tree:dispose()
end

function TestGameState.test_defaults_are_sensible()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  local p = gs.core.entity:get_position()
  lu.assertEquals(p.x, 0)
  lu.assertEquals(p.y, 0)
  lu.assertEquals(p.z, 0)
  lu.assertEquals(gs.mode:now(), "Pregame")
  tree:dispose()
end

function TestGameState.test_zones_created_and_ticked_with_game_tick()
  local tick = GameTick.new(0.05)
  local gs = GameState.new({ game_tick = tick })
  local tree = SpokeTree.spawn_manual(gs)

  lu.assertNotNil(gs.ground_zone)
  lu.assertNotNil(gs.power_zone)
  lu.assertNotNil(gs.radar_zone)
  lu.assertNotNil(gs.turret_zone)
  lu.assertNotNil(gs.repair_zone)
  lu.assertNotNil(gs.enemy_zone)

  local collider = gs.ground_zone:add_collider({ name = "mover" }, function()
    return { center = { x = tick:time(), y = 0, z = 0 }, radius = 1 }
  end)

  tick:tick(0.05)
  local p = collider.circle.center
  lu.assertAlmostEquals(p.x, 0.05, 1e-9)

  -- 新 zone 同样随 game_tick 刷新。
  local radar_mover = gs.radar_zone:add_collider({ name = "radar_mover" }, function()
    return { center = { x = tick:time(), y = 0, z = 0 }, radius = 1 }
  end)
  tick:tick(0.05)
  lu.assertAlmostEquals(radar_mover.circle.center.x, 0.10, 1e-9)

  tree:dispose()
end

function TestGameState.test_zones_not_created_without_game_tick()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)

  lu.assertNil(gs.ground_zone)
  lu.assertNil(gs.power_zone)
  lu.assertNil(gs.radar_zone)
  lu.assertNil(gs.turret_zone)
  lu.assertNil(gs.repair_zone)
  lu.assertNil(gs.enemy_zone)

  tree:dispose()
end

function TestGameState.test_resources_remaining_always_present()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)

  lu.assertNotNil(gs.resources_remaining)
  lu.assertEquals(gs.resources_remaining:now(), 0)

  tree:dispose()
end

function TestGameState.test_resources_depleted_while_playing_triggers_victory()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  gs.resources_remaining:set(2)
  gs:start_game()
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Playing")

  gs.resources_remaining:set(0)
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Victory")
  tree:dispose()
end

function TestGameState.test_resources_depleted_before_playing_does_not_trigger_victory()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  gs.resources_remaining:set(0)
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Pregame")
  tree:dispose()
end

function TestGameState.test_starting_with_no_resources_triggers_victory()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)
  gs.resources_remaining:set(0)
  gs:start_game()
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Victory")
  tree:dispose()
end

function TestGameState.test_external_core_mode_starts_nil_and_can_be_assigned()
  local tick = GameTick.new(0.05)
  local gs = GameState.new({ game_tick = tick, core = "external" })
  local tree = SpokeTree.spawn_manual(gs)

  lu.assertNil(gs.core)

  local fake_entity = { get_position = function() return { x = 0, y = 0, z = 0 } end }
  local fake_core = {
    entity = fake_entity,
    health = { is_alive = require("src.spoke.reactive.state").new(true) },
  }
  gs.core = fake_core
  gs.resources_remaining:set(1)

  gs:start_game()
  tree:flush()

  lu.assertEquals(gs.mode:now(), "Playing")

  tree:dispose()
end

function TestGameState.test_external_core_dead_in_playing_triggers_game_over()
  local tick = GameTick.new(0.05)
  local gs = GameState.new({ game_tick = tick, core = "external" })
  local tree = SpokeTree.spawn_manual(gs)

  local State = require("src.spoke.reactive.state")
  local fake_core = {
    entity = { get_position = function() return { x = 0, y = 0, z = 0 } end },
    health = { is_alive = State.new(true) },
  }
  gs.core = fake_core
  gs.resources_remaining:set(1)

  gs:start_game()
  tree:flush()
  lu.assertEquals(gs.mode:now(), "Playing")

  fake_core.health.is_alive:set(false)
  tree:flush()
  lu.assertEquals(gs.mode:now(), "GameOver")

  tree:dispose()
end

function TestGameState.test_default_core_mode_unchanged()
  local gs = GameState.new({})
  local tree = SpokeTree.spawn_manual(gs)

  lu.assertNotNil(gs.core)
  lu.assertNotNil(gs.core.entity)
  lu.assertNotNil(gs.core.health)

  tree:dispose()
end
