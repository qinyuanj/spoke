-- Pool 测试

local lu = require("luaunit")
local spoke = require("src.spoke")
local SpokeTree = spoke.SpokeTree
local Epoch = spoke.Epoch
local State = spoke.State
local Effect = spoke.Effect
local host = require("examples.base_defence.host_mock")
local Pool = require("examples.base_defence.pool")

TestPool = {}

function TestPool:setUp()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
end

function TestPool:tearDown()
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

local function make_context(self)
  local pool = Pool.new({ host = host })
  local tree = SpokeTree.spawn_manual(pool)
  tree:flush()
  return { pool = pool, tree = tree }
end

function TestPool:test_first_spawn_creates_entity_and_mounts_epoch()
  local ctx = make_context(self)
  local init_calls = 0
  local Turret = Epoch.extend("Turret", {
    init = function(self, s)
      init_calls = init_calls + 1
      s:on_cleanup(function()
        self.cleaned = true
      end)
    end,
  })
  local spec = {
    key = "turret",
    prefab = "turret",
    create = function(c)
      lu.assertNotNil(c.entity)
      lu.assertEquals(c.entity.prefab, "turret")
      lu.assertEquals(c.position, { x = 1, y = 2, z = 3 })
      return Turret.new()
    end,
  }

  local inst = ctx.pool:spawn(spec, { x = 1, y = 2, z = 3 })

  lu.assertNotNil(inst)
  lu.assertNotNil(inst.entity)
  lu.assertEquals(inst.entity.prefab, "turret")
  lu.assertEquals(inst.entity:get_position(), { x = 1, y = 2, z = 3 })
  lu.assertTrue(inst.entity:is_active())
  lu.assertEquals(init_calls, 1)
  lu.assertEquals(ctx.pool:idle_count("turret"), 0)
end

function TestPool:test_despawn_disables_entity_and_detaches_epoch()
  local ctx = make_context(self)
  local cleaned = false
  local Turret = Epoch.extend("Turret", {
    init = function(self, s)
      s:on_cleanup(function()
        cleaned = true
      end)
    end,
  })
  local spec = {
    key = "turret",
    prefab = "turret",
    create = function()
      return Turret.new()
    end,
  }
  local inst = ctx.pool:spawn(spec, { x = 0, y = 0, z = 0 })

  ctx.pool:despawn(inst)

  lu.assertFalse(inst.entity:is_active())
  lu.assertTrue(cleaned)
  lu.assertEquals(ctx.pool:idle_count("turret"), 1)
  lu.assertNotNil(host.entity.by_id[inst.entity.id])
end

function TestPool:test_respawn_reuses_entity_and_resets_epoch()
  local ctx = make_context(self)
  local inits = 0
  local cleanups = 0
  local Turret = Epoch.extend("Turret", {
    init = function(self, s)
      inits = inits + 1
      s:on_cleanup(function()
        cleanups = cleanups + 1
      end)
    end,
  })
  local spec = {
    key = "turret",
    prefab = "turret",
    create = function()
      return Turret.new()
    end,
  }
  local inst1 = ctx.pool:spawn(spec, { x = 0, y = 0, z = 0 })
  local entity_id = inst1.entity.id

  ctx.pool:despawn(inst1)
  lu.assertEquals(cleanups, 1)

  local inst2 = ctx.pool:spawn(spec, { x = 5, y = 0, z = 5 })

  lu.assertEquals(inst2.entity.id, entity_id)
  lu.assertEquals(inst2.entity:get_position(), { x = 5, y = 0, z = 5 })
  lu.assertTrue(inst2.entity:is_active())
  lu.assertEquals(inits, 2)
  lu.assertEquals(cleanups, 1)
  lu.assertEquals(ctx.pool:idle_count("turret"), 0)
end

function TestPool:test_different_keys_do_not_share_idle_stack()
  local ctx = make_context(self)
  local spec_a = {
    key = "a",
    prefab = "a",
    create = function()
      return Epoch.new()
    end,
  }
  local spec_b = {
    key = "b",
    prefab = "b",
    create = function()
      return Epoch.new()
    end,
  }
  local inst_a = ctx.pool:spawn(spec_a, { x = 0, y = 0, z = 0 })
  local inst_b = ctx.pool:spawn(spec_b, { x = 0, y = 0, z = 0 })

  ctx.pool:despawn(inst_a)

  lu.assertEquals(ctx.pool:idle_count("a"), 1)
  lu.assertEquals(ctx.pool:idle_count("b"), 0)

  ctx.pool:despawn(inst_b)

  lu.assertEquals(ctx.pool:idle_count("a"), 1)
  lu.assertEquals(ctx.pool:idle_count("b"), 1)
end

function TestPool:test_foreign_instance_despawn_destroys_entity()
  local ctx = make_context(self)
  local foreign = host.entity.spawn("foreign", { x = 0, y = 0, z = 0 })
  local id = foreign.id
  lu.assertNotNil(host.entity.by_id[id])

  ctx.pool:despawn({ entity = foreign, spec = { key = "x", prefab = "x" } })

  lu.assertNil(host.entity.by_id[id])
end

function TestPool:test_despawn_is_idempotent()
  local ctx = make_context(self)
  local spec = {
    key = "turret",
    prefab = "turret",
    create = function()
      return Epoch.new()
    end,
  }
  local inst = ctx.pool:spawn(spec, { x = 0, y = 0, z = 0 })

  ctx.pool:despawn(inst)
  lu.assertEquals(ctx.pool:idle_count("turret"), 1)

  ctx.pool:despawn(inst)
  lu.assertEquals(ctx.pool:idle_count("turret"), 1)
  lu.assertNotNil(host.entity.by_id[inst.entity.id])
  lu.assertFalse(inst.entity:is_active())
end

function TestPool:test_self_despawn_from_own_effect_recycles()
  local ctx = make_context(self)
  local inst_ref = {}
  local epoch_ref = {}
  local SelfRecycle = Epoch.extend("SelfRecycle", {
    constructor = function(self)
      self.die = State.new(false)
    end,
    init = function(self, s)
      local pool = ctx.pool
      local ref = inst_ref
      s:call(Effect.new("SelfRecycle.despawn", function(s2)
        if s2:d(self.die) then
          pool:despawn(ref.inst)
        end
      end, self.die))
    end,
  })
  local spec = {
    key = "self_recycle",
    prefab = "self_recycle",
    create = function()
      local e = SelfRecycle.new()
      epoch_ref.epoch = e
      return e
    end,
  }

  local inst = ctx.pool:spawn(spec, { x = 0, y = 0, z = 0 })
  inst_ref.inst = inst
  local entity_id = inst.entity.id
  lu.assertEquals(ctx.pool:idle_count("self_recycle"), 0)

  epoch_ref.epoch.die:set(true)
  ctx.tree:flush()

  lu.assertFalse(inst.entity:is_active())
  lu.assertEquals(ctx.pool:idle_count("self_recycle"), 1)
  lu.assertNotNil(host.entity.by_id[entity_id])
end

function TestPool:test_pool_detach_cleans_up_alive_entities()
  local ctx = make_context(self)
  local spec = {
    key = "turret",
    prefab = "turret",
    create = function()
      return Epoch.new()
    end,
  }
  local inst = ctx.pool:spawn(spec, { x = 0, y = 0, z = 0 })
  local entity_id = inst.entity.id
  lu.assertNotNil(host.entity.by_id[entity_id])

  ctx.tree:dispose()
  self.tree = nil

  lu.assertNil(host.entity.by_id[entity_id])
  lu.assertEquals(ctx.pool:idle_count("turret"), 0)
end

function TestPool:test_spawn_create_error_rolls_back_entity()
  local ctx = make_context(self)
  local should_fail = true
  local Turret = Epoch.extend("Turret", {
    init = function(self, s)
      s:on_cleanup(function()
        self.cleaned = true
      end)
    end,
  })
  local spec = {
    key = "turret",
    prefab = "turret",
    create = function()
      if should_fail then
        error("create failed")
      end
      return Turret.new()
    end,
  }

  -- 第一次 spawn 抛错，新建实体应被销毁
  lu.assertErrorMsgContains("create failed", function()
    ctx.pool:spawn(spec, { x = 0, y = 0, z = 0 })
  end)
  lu.assertEquals(ctx.pool:idle_count("turret"), 0)
  lu.assertEquals(host.entity.next_id, 2)
  lu.assertEquals(#host.entity.all(), 0)

  -- 成功 spawn 一次并 despawn，让实体进入 idle
  should_fail = false
  local inst = ctx.pool:spawn(spec, { x = 1, y = 0, z = 0 })
  local entity_id = inst.entity.id
  ctx.pool:despawn(inst)
  lu.assertEquals(ctx.pool:idle_count("turret"), 1)

  -- 复用时 create 抛错，实体应回到 idle 栈，不额外新建
  should_fail = true
  lu.assertErrorMsgContains("create failed", function()
    ctx.pool:spawn(spec, { x = 2, y = 0, z = 0 })
  end)
  lu.assertEquals(ctx.pool:idle_count("turret"), 1)
  lu.assertEquals(host.entity.by_id[entity_id].id, entity_id)
  lu.assertFalse(host.entity.by_id[entity_id]:is_active())
end
