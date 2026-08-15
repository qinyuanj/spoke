-- 05_BaseDefence 碰撞世界（朴素 O(n^2) 全配对实现）。
--
-- 行为等价于上游 Spatial/CollisionWorld.cs + Circle.cs 的公开契约：
--   - Collider：可被检测的圆，绑定一个 owner，每 tick 重采样位置；
--   - Sensor：只"看别人"、不被别人看到的探测圆；
--   - Overlaps：按 XZ 距离近→远排序的 collider 列表，只在内容变化时发布；
--   - Query：一次性立即查询与给定圆重叠的 collider。
--
-- 本切片采用 O(n^2) 全配对以锁定接口与行为；空间哈希优化留在 ticket #22，
-- 届时会替换内部实现而保持本文件导出的 API 不变。

local State = require("src.spoke.reactive.state")

local CollisionWorld = {}
CollisionWorld.__index = CollisionWorld

local Body = {}
Body.__index = Body

--- 判断两个圆在 XZ 平面是否重叠（恰相切不算）。
local function circles_overlap(a, b)
  local reach = a.radius + b.radius
  local dx = a.center.x - b.center.x
  local dz = a.center.z - b.center.z
  return dx * dx + dz * dz < reach * reach
end

--- 创建一个新的碰撞世界。
function CollisionWorld.new()
  return setmetatable({
    _bodies = {}, -- 所有存活的 body（collider + sensor）
  }, CollisionWorld)
end

--- 添加一个可被检测的 collider。
-- @param owner 本 collider 代表的宿主对象
-- @param get_circle 每 tick 调用以重新采样当前 circle 的函数
-- @param filter 可选：fn(other_owner)->bool，只接受返回为真的 collider
-- @return body 包含 circle、overlaps（State）、owner、dispose
function CollisionWorld:add_collider(owner, get_circle, filter)
  local body = setmetatable({
    owner = owner,
    get_circle = get_circle,
    filter = filter,
    detectable = true,
    circle = get_circle(),
    overlaps = State.new({}),
    _world = self,
    _disposed = false,
  }, Body)
  table.insert(self._bodies, body)
  return body
end

--- 添加一个只检测别人、不被检测的 sensor。
-- @param get_circle 每 tick 调用以重新采样当前 circle 的函数
-- @param filter 可选：fn(other_owner)->bool，只接受返回为真的 collider
-- @return body 包含 circle、overlaps（State）、dispose；无 owner
function CollisionWorld:add_sensor(get_circle, filter)
  local body = setmetatable({
    owner = nil,
    get_circle = get_circle,
    filter = filter,
    detectable = false,
    circle = get_circle(),
    overlaps = State.new({}),
    _world = self,
    _disposed = false,
  }, Body)
  table.insert(self._bodies, body)
  return body
end

--- 重采样所有 body 的 circle，重算并发布变化的 overlaps。
function CollisionWorld:tick()
  -- 先重采样，保证本帧所有配对都基于最新位置。
  for _, body in ipairs(self._bodies) do
    body.circle = body.get_circle()
  end

  -- 全配对重算 overlaps。
  for _, body in ipairs(self._bodies) do
    local sorted = {}
    for _, other in ipairs(self._bodies) do
      if other.detectable and other ~= body then
        local pass_filter = body.filter == nil or body.filter(other.owner)
        if pass_filter and circles_overlap(body.circle, other.circle) then
          local dx = body.circle.center.x - other.circle.center.x
          local dz = body.circle.center.z - other.circle.center.z
          table.insert(sorted, {
            body = other,
            dist2 = dx * dx + dz * dz,
          })
        end
      end
    end

    table.sort(sorted, function(lhs, rhs)
      return lhs.dist2 < rhs.dist2
    end)

    local current = body.overlaps:now()
    local same = #current == #sorted
    if same then
      for i, item in ipairs(sorted) do
        if current[i] ~= item.body then
          same = false
          break
        end
      end
    end

    if not same then
      local next_overlaps = {}
      for i, item in ipairs(sorted) do
        next_overlaps[i] = item.body
      end
      body.overlaps:set(next_overlaps)
    end
  end
end

--- 一次性立即查询与给定 circle 重叠的 collider body（近→远）。
-- 使用最近一次 tick（或 add 时）采样的 circle，不触发 overlaps 发布。
function CollisionWorld:query(area)
  local sorted = {}
  for _, body in ipairs(self._bodies) do
    if body.detectable and circles_overlap(area, body.circle) then
      local dx = area.center.x - body.circle.center.x
      local dz = area.center.z - body.circle.center.z
      table.insert(sorted, {
        body = body,
        dist2 = dx * dx + dz * dz,
      })
    end
  end

  table.sort(sorted, function(lhs, rhs)
    return lhs.dist2 < rhs.dist2
  end)

  local result = {}
  for i, item in ipairs(sorted) do
    result[i] = item.body
  end
  return result
end

--- 将本 body 从世界移除并发布空 overlaps；幂等。
function Body:dispose()
  if self._disposed then
    return
  end
  self._disposed = true

  local bodies = self._world._bodies
  for i, b in ipairs(bodies) do
    if b == self then
      table.remove(bodies, i)
      break
    end
  end

  self.overlaps:set({})
end

return CollisionWorld
