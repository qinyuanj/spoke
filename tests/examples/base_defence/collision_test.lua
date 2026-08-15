-- CollisionWorld 行为契约测试（朴素 O(n) 全配对实现）。
--
-- 对应上游 05_BaseDefence Spatial/CollisionWorld.cs + Circle.cs 的公开行为，
-- 本切片用 O(n^2) 全配对满足接口与语义；后续 ticket #22 会在同一接口下
-- 替换为空间哈希实现。
local lu = require("luaunit")
local CollisionWorld = require("examples.base_defence.collision")

local function circle(x, z, r)
  return { center = { x = x, y = 0, z = z }, radius = r }
end

local function owners_of(bodies)
  local out = {}
  for _, b in ipairs(bodies) do
    out[#out + 1] = b.owner
  end
  return out
end

TestCollisionWorld = {}

function TestCollisionWorld.test_colliders_see_each_other_and_sensor_sees_only_collider()
  local world = CollisionWorld.new()

  local owner_a = { name = "a" }
  local owner_b = { name = "b" }

  local a = world:add_collider(owner_a, function()
    return circle(0, 0, 2)
  end)
  local b = world:add_collider(owner_b, function()
    return circle(1, 0, 2)
  end)
  local s = world:add_sensor(function()
    return circle(0.5, 0, 5)
  end)

  world:tick()

  -- collider 互相发现
  lu.assertEquals(owners_of(a.overlaps:now()), { owner_b })
  lu.assertEquals(owners_of(b.overlaps:now()), { owner_a })
  -- sensor 看到 collider，但看不到 sensor
  lu.assertEquals(owners_of(s.overlaps:now()), { owner_a, owner_b })
  -- collider 看不到 sensor
  lu.assertEquals(owners_of(a.overlaps:now()), { owner_b })
  lu.assertEquals(owners_of(b.overlaps:now()), { owner_a })

  a:dispose()
  b:dispose()
  s:dispose()
end

function TestCollisionWorld.test_overlaps_sorted_nearest_to_farthest()
  local world = CollisionWorld.new()

  local owner_near = { name = "near" }
  local owner_mid = { name = "mid" }
  local owner_far = { name = "far" }

  local sensor = world:add_sensor(function()
    return circle(0, 0, 10)
  end)
  local near = world:add_collider(owner_near, function()
    return circle(1, 0, 1)
  end)
  local mid = world:add_collider(owner_mid, function()
    return circle(3, 0, 1)
  end)
  local far = world:add_collider(owner_far, function()
    return circle(5, 0, 1)
  end)

  world:tick()

  lu.assertEquals(owners_of(sensor.overlaps:now()), { owner_near, owner_mid, owner_far })

  sensor:dispose()
  near:dispose()
  mid:dispose()
  far:dispose()
end

function TestCollisionWorld.test_overlaps_refresh_only_after_tick()
  local world = CollisionWorld.new()

  local owner_a = { name = "a" }
  local owner_b = { name = "b" }

  local a_circle = circle(0, 0, 2)
  local b_circle = circle(1, 0, 2)

  local a = world:add_collider(owner_a, function()
    return a_circle
  end)
  local b = world:add_collider(owner_b, function()
    return b_circle
  end)

  world:tick()
  lu.assertEquals(owners_of(a.overlaps:now()), { owner_b })

  -- 移动 b 使其远离，但未 tick
  b_circle.center.x = 10
  lu.assertEquals(owners_of(a.overlaps:now()), { owner_b })

  world:tick()
  lu.assertEquals(owners_of(a.overlaps:now()), {})

  a:dispose()
  b:dispose()
end

function TestCollisionWorld.test_no_publish_when_content_unchanged()
  local world = CollisionWorld.new()

  local owner_a = { name = "a" }
  local owner_b = { name = "b" }

  local a = world:add_collider(owner_a, function()
    return circle(0, 0, 2)
  end)
  local b = world:add_collider(owner_b, function()
    return circle(1, 0, 2)
  end)

  world:tick()

  local calls = 0
  local handle = a.overlaps:subscribe(function()
    calls = calls + 1
  end)

  world:tick()
  world:tick()

  lu.assertEquals(calls, 0)

  handle:dispose()
  a:dispose()
  b:dispose()
end

function TestCollisionWorld.test_dispose_removes_from_others_and_clears_self_and_is_idempotent()
  local world = CollisionWorld.new()

  local owner_a = { name = "a" }
  local owner_b = { name = "b" }

  local a = world:add_collider(owner_a, function()
    return circle(0, 0, 2)
  end)
  local b = world:add_collider(owner_b, function()
    return circle(1, 0, 2)
  end)

  world:tick()
  lu.assertEquals(owners_of(a.overlaps:now()), { owner_b })
  lu.assertEquals(owners_of(b.overlaps:now()), { owner_a })

  a:dispose()

  -- dispose 立即清空自身 overlaps
  lu.assertEquals(owners_of(a.overlaps:now()), {})

  -- 再次 dispose 幂等，不抛错、状态保持为空
  local ok = pcall(function()
    a:dispose()
  end)
  lu.assertTrue(ok)
  lu.assertEquals(owners_of(a.overlaps:now()), {})

  -- b 在 tick 后刷新，a 已消失
  world:tick()
  lu.assertEquals(owners_of(b.overlaps:now()), {})

  b:dispose()
end

function TestCollisionWorld.test_query_immediate_and_excludes_sensors()
  local world = CollisionWorld.new()

  local owner_a = { name = "a" }
  local owner_b = { name = "b" }

  local a = world:add_collider(owner_a, function()
    return circle(0, 0, 2)
  end)
  local b = world:add_collider(owner_b, function()
    return circle(1, 0, 2)
  end)
  local s = world:add_sensor(function()
    return circle(0.5, 0, 5)
  end)

  -- 未 tick 也可立即查询（使用 add 时采样的 circle）
  local hits = world:query(circle(0.5, 0, 5))
  lu.assertEquals(owners_of(hits), { owner_a, owner_b })

  -- query 不含 sensor
  for _, hit in ipairs(hits) do
    lu.assertNotNil(hit.owner)
  end

  a:dispose()
  b:dispose()
  s:dispose()
end

function TestCollisionWorld.test_filter_filters_overlaps()
  local world = CollisionWorld.new()

  local owner_a = { name = "a" }
  local owner_b = { name = "b" }
  local owner_c = { name = "c" }

  local a = world:add_collider(owner_a, function()
    return circle(0, 0, 2)
  end)
  local b = world:add_collider(owner_b, function()
    return circle(1, 0, 2)
  end)
  local s = world:add_sensor(function()
    return circle(0.5, 0, 5)
  end, function(other_owner)
    return other_owner.name == "a"
  end)

  world:tick()

  -- sensor 的 filter 只让它看到 a
  lu.assertEquals(owners_of(s.overlaps:now()), { owner_a })

  -- collider c 的 filter 只让它看到 a（排除 b，也排除自己）
  local c = world:add_collider(owner_c, function()
    return circle(0.5, 0, 5)
  end, function(other_owner)
    return other_owner.name == "a"
  end)

  world:tick()
  lu.assertEquals(owners_of(c.overlaps:now()), { owner_a })

  a:dispose()
  b:dispose()
  s:dispose()
  c:dispose()
end

function TestCollisionWorld.test_exactly_touching_does_not_overlap()
  local world = CollisionWorld.new()

  local owner_a = { name = "a" }
  local owner_b = { name = "b" }

  local a = world:add_collider(owner_a, function()
    return circle(0, 0, 1)
  end)
  local b = world:add_collider(owner_b, function()
    return circle(2, 0, 1)
  end)

  world:tick()

  -- 圆心距 2 == r1+r2，恰相切不算重叠
  lu.assertEquals(owners_of(a.overlaps:now()), {})
  lu.assertEquals(owners_of(b.overlaps:now()), {})

  a:dispose()
  b:dispose()
end
