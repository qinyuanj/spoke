-- Health 模块测试
local lu = require("luaunit")
local spoke = require("src.spoke")
local Health = require("examples.base_defence.health")

TestHealth = {}

function TestHealth.test_initial_state_is_full_health()
  local h
  local tree = spoke.SpokeTree.spawn(spoke.LambdaEpoch.new("root", function(s)
    h = Health.attach(s, { max_hp = 10 })
  end))

  lu.assertEquals(h.hp_fraction:now(), 1)
  lu.assertTrue(h.is_alive:now())

  tree:dispose()
end

function TestHealth.test_damage_reduces_hp_fraction_and_fires_damaged_per_call()
  local h
  local damaged_count = 0
  local tree = spoke.SpokeTree.spawn(spoke.LambdaEpoch.new("root", function(s)
    h = Health.attach(s, { max_hp = 10 })
    h.damaged:subscribe(function()
      damaged_count = damaged_count + 1
    end)
  end))

  h:damage(3)
  lu.assertEquals(damaged_count, 1)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0.7, 1e-9)
  lu.assertTrue(h.is_alive:now())

  h:damage(4)
  lu.assertEquals(damaged_count, 2)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0.3, 1e-9)
  lu.assertTrue(h.is_alive:now())

  tree:dispose()
end

function TestHealth.test_damage_to_zero_kills_and_floors()
  local h
  local tree = spoke.SpokeTree.spawn(spoke.LambdaEpoch.new("root", function(s)
    h = Health.attach(s, { max_hp = 10 })
  end))

  h:damage(10)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0, 1e-9)
  lu.assertFalse(h.is_alive:now())

  h:damage(5)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0, 1e-9)
  lu.assertFalse(h.is_alive:now())

  tree:dispose()
end

function TestHealth.test_repair_heals_but_no_op_when_dead()
  local h
  local tree = spoke.SpokeTree.spawn(spoke.LambdaEpoch.new("root", function(s)
    h = Health.attach(s, { max_hp = 10 })
  end))

  h:damage(6)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0.4, 1e-9)

  h:repair(2)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0.6, 1e-9)
  lu.assertTrue(h.is_alive:now())

  h:damage(10)
  lu.assertFalse(h.is_alive:now())

  h:repair(100)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0, 1e-9)
  lu.assertFalse(h.is_alive:now())

  tree:dispose()
end

function TestHealth.test_repair_floors_at_full_health()
  local h
  local tree = spoke.SpokeTree.spawn(spoke.LambdaEpoch.new("root", function(s)
    h = Health.attach(s, { max_hp = 10 })
  end))

  h:damage(2)
  h:repair(5)
  lu.assertAlmostEquals(h.hp_fraction:now(), 1, 1e-9)
  lu.assertTrue(h.is_alive:now())

  tree:dispose()
end

function TestHealth.test_detach_resets_to_full_health()
  local h
  local tree = spoke.SpokeTree.spawn(spoke.LambdaEpoch.new("root", function(s)
    h = Health.attach(s, { max_hp = 10 })
  end))

  h:damage(7)
  lu.assertAlmostEquals(h.hp_fraction:now(), 0.3, 1e-9)

  tree:dispose()

  lu.assertAlmostEquals(h.hp_fraction:now(), 1, 1e-9)
  lu.assertTrue(h.is_alive:now())
end
