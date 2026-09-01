-- PowerNode 电力网测试（拓扑 / 断电传播 / debounce / 窃取）。
--
-- 对应上游 Examples/05_BaseDefence/Scripts/Units/Buildings/PowerNode.cs 的行为：
--   - 节点构成以 root（Core）为根的树：receiver 从覆盖自己的 provider 取电，
--     只有链路通到 root 才有电；
--   - has_power 变化有 0.15s debounce（游戏时间）；
--   - 更近的 provider 可窃取节点，但不能窃取自己的祖先（防环）；
--   - provider 失电/出范围/禁用时，下游节点经 debounce 后断电。
local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local GameTick = require("examples.base_defence.game_tick")
local CollisionWorld = require("examples.base_defence.collision")
local PowerNode = require("examples.base_defence.power_node")

TestPowerNode = {}

local STEP = 0.05
local DEBOUNCE = 0.15

function TestPowerNode:setUp()
  self.game_tick = GameTick.new(STEP)
  self.power_zone = CollisionWorld.new()
  -- 上游 GameState.LateUpdate 每帧 tick 碰撞世界；这里挂到 game_tick 上。
  self.game_tick:listen(function()
    self.power_zone:tick()
  end)
  self.trees = {}
end

function TestPowerNode:tearDown()
  for _, tree in ipairs(self.trees) do
    tree:dispose()
  end
  self.trees = {}
end

-- 挂载一个 PowerNode 到独立的 Auto 树。position 表可被测试原地修改模拟移动。
function TestPowerNode:spawn_node(opts)
  opts = opts or {}
  local node = PowerNode.new({
    is_root = opts.is_root or false,
    receive_range = opts.receive_range or 0.1,
    provide_range = opts.provide_range or 0,
    position = opts.position or { x = 0, y = 0, z = 0 },
    power_zone = self.power_zone,
    game_tick = self.game_tick,
  })
  local tree = SpokeTree.spawn(node)
  self.trees[#self.trees + 1] = tree
  return node, tree
end

function TestPowerNode:test_root_has_power_immediately()
  local root = self:spawn_node({ is_root = true, provide_range = 4 })
  lu.assertTrue(root.has_power:now())
  lu.assertTrue(root:is_leaf() == false)
end

function TestPowerNode:test_receiver_in_range_gains_power_after_debounce()
  local root = self:spawn_node({ is_root = true, provide_range = 4 })
  local receiver = self:spawn_node({ position = { x = 2, y = 0, z = 0 } })

  -- 未 tick 前没有 parent（overlaps 还没发布）。
  lu.assertNil(receiver.parent:now())
  lu.assertFalse(receiver.has_power:now())

  -- 第一次 zone tick：建立 parent，但 debounce 未满。
  self.game_tick:advance(STEP)
  lu.assertIs(receiver.parent:now(), root)
  lu.assertFalse(receiver.has_power:now())

  -- debounce 满后得电。
  self.game_tick:advance(DEBOUNCE)
  lu.assertTrue(receiver.has_power:now())
end

function TestPowerNode:test_receiver_out_of_range_stays_unpowered()
  self:spawn_node({ is_root = true, provide_range = 4 })
  local receiver = self:spawn_node({ position = { x = 10, y = 0, z = 0 } })

  self.game_tick:advance(1)
  lu.assertNil(receiver.parent:now())
  lu.assertFalse(receiver.has_power:now())
end

function TestPowerNode:test_power_chains_through_relay()
  self:spawn_node({ is_root = true, provide_range = 4 })
  local relay = self:spawn_node({
    position = { x = 3, y = 0, z = 0 },
    provide_range = 4,
  })
  local leaf = self:spawn_node({ position = { x = 6, y = 0, z = 0 } })

  self.game_tick:advance(2)

  lu.assertTrue(relay.has_power:now())
  lu.assertIs(leaf.parent:now(), relay)
  lu.assertTrue(leaf.has_power:now())
end

function TestPowerNode:test_leaf_node_never_provides()
  -- root 覆盖 leaf（2.9 < 3+0.1）但覆盖不到 other（3.4 > 3+0.1）。
  self:spawn_node({ is_root = true, provide_range = 3 })
  local leaf = self:spawn_node({ position = { x = 2.9, y = 0, z = 0 } })
  local other = self:spawn_node({ position = { x = 3.4, y = 0, z = 0 } })

  self.game_tick:advance(2)

  lu.assertTrue(leaf:is_leaf())
  lu.assertTrue(leaf.has_power:now())
  -- other 不在 root 覆盖内，且 leaf 不供电 → 无电。
  lu.assertNil(other.parent:now())
  lu.assertFalse(other.has_power:now())
end

function TestPowerNode:test_nearer_provider_steals_node()
  local root = self:spawn_node({ is_root = true, provide_range = 10 })
  local receiver = self:spawn_node({ position = { x = 5, y = 0, z = 0 } })

  self.game_tick:advance(1)
  lu.assertIs(receiver.parent:now(), root)
  lu.assertTrue(receiver.has_power:now())

  -- 更近的 relay 上线并得电后窃取 receiver。
  local relay = self:spawn_node({
    position = { x = 4.6, y = 0, z = 0 },
    provide_range = 4,
  })
  self.game_tick:advance(2)

  lu.assertTrue(relay.has_power:now())
  lu.assertIs(receiver.parent:now(), relay)
  lu.assertTrue(receiver.has_power:now())
end

function TestPowerNode:test_no_steal_from_own_ancestor()
  local root = self:spawn_node({ is_root = true, provide_range = 10 })
  local a = self:spawn_node({ position = { x = 5, y = 0, z = 0 }, provide_range = 10 })
  local b = self:spawn_node({ position = { x = 6, y = 0, z = 0 }, provide_range = 10 })

  self.game_tick:advance(2)
  lu.assertIs(a.parent:now(), root)
  lu.assertIs(b.parent:now(), a)

  -- b 离 a 比 root 离 a 更近，但 a 是 b 的祖先：不许窃取（否则成环）。
  self.game_tick:advance(2)
  lu.assertIs(a.parent:now(), root)
  lu.assertIs(b.parent:now(), a)
  lu.assertTrue(a.has_power:now())
  lu.assertTrue(b.has_power:now())
end

function TestPowerNode:test_parent_dropped_when_provider_moves_out_of_range()
  local root_pos = { x = 0, y = 0, z = 0 }
  local root = self:spawn_node({ is_root = true, provide_range = 4, position = root_pos })
  local receiver = self:spawn_node({ position = { x = 2, y = 0, z = 0 } })

  self.game_tick:advance(1)
  lu.assertTrue(receiver.has_power:now())

  -- root 移走：receiver 立即丢 parent，debounce 后断电。
  root_pos.x = 20
  self.game_tick:advance(STEP)
  lu.assertNil(receiver.parent:now())
  lu.assertTrue(receiver.has_power:now()) -- debounce 中

  self.game_tick:advance(DEBOUNCE + STEP)
  lu.assertFalse(receiver.has_power:now())
end

function TestPowerNode:test_debounce_absorbs_brief_outage()
  local root_pos = { x = 0, y = 0, z = 0 }
  self:spawn_node({ is_root = true, provide_range = 4, position = root_pos })
  local receiver = self:spawn_node({ position = { x = 2, y = 0, z = 0 } })

  self.game_tick:advance(1)
  lu.assertTrue(receiver.has_power:now())

  local changes = 0
  local handle = receiver.has_power:subscribe(function()
    changes = changes + 1
  end)

  -- 短暂出范围（0.1s < debounce 0.15s）后恢复：不掉电。
  root_pos.x = 20
  self.game_tick:advance(0.1)
  root_pos.x = 0
  self.game_tick:advance(0.5)

  lu.assertTrue(receiver.has_power:now())
  lu.assertEquals(changes, 0)

  handle:dispose()
end

function TestPowerNode:test_disabled_root_cuts_power_downstream()
  local root = self:spawn_node({ is_root = true, provide_range = 4 })
  local relay = self:spawn_node({ position = { x = 3, y = 0, z = 0 }, provide_range = 4 })
  local leaf = self:spawn_node({ position = { x = 6, y = 0, z = 0 } })

  self.game_tick:advance(2)
  lu.assertTrue(leaf.has_power:now())

  -- 禁用 root（对应上游 Behaviour.enabled = false，如 Core 死亡）。
  root.is_enabled:set(false)

  self.game_tick:advance(2)
  lu.assertFalse(root.has_power:now())
  lu.assertFalse(relay.has_power:now())
  lu.assertFalse(leaf.has_power:now())
  lu.assertNil(relay.parent:now())
  lu.assertNil(leaf.parent:now())
end

function TestPowerNode:test_all_lists_mounted_nodes()
  local before = #PowerNode.all:now()
  local root, root_tree = self:spawn_node({ is_root = true, provide_range = 4 })
  local receiver = self:spawn_node({ position = { x = 2, y = 0, z = 0 } })

  local all = PowerNode.all:now()
  lu.assertEquals(#all, before + 2)

  -- detach 后移除。
  root_tree:dispose()
  -- 从待清理列表移除的是下标 1 的 root_tree（receiver 树留给 tearDown）。
  table.remove(self.trees, 1)
  all = PowerNode.all:now()
  lu.assertEquals(#all, before + 1)
  lu.assertEquals(all[#all], receiver)
end
