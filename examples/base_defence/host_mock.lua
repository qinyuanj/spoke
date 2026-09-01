-- 05_BaseDefence 本机演示 harness：在 examples.host_mock 之上扩展宿主面，
-- 只增加该示例需要的能力（EUI 颜色/环/线、实体位置、输入信号）。
-- 不修改底层 host_mock，真实语义见 docs/adr/0006-base-defence-coroutine-via-lua-coroutines.md。
--
-- 宿主面的四个 mock 域各成模块：EUI 节点树见 eui_mock、输入信号见
-- input_mock（本文件组装进 host.eui / host.input），实体 mock 与场景重载
-- 仍由本文件实现。

local base_host = require("examples.host_mock")
local eui = require("examples.base_defence.eui_mock")
local input = require("examples.base_defence.input_mock")

local host = {}
setmetatable(host, { __index = base_host })

-- ═══ EUI 扩展：保留 set_text/set_visible，新增颜色、覆盖环、连线 ═══
-- 节点树本身在 eui_mock.lua 中实现（命中闪烁 → 节点变色；覆盖圈/电力线
-- 用 EUI ring/line 状态表达，便于无头断言）。
host.eui = eui

local function copy_color(c)
  if type(c) == "table" then
    local r = c.r or c[1] or 1
    local g = c.g or c[2] or 1
    local b = c.b or c[3] or 1
    local a = c.a or c[4] or 1
    return { r = r, g = g, b = b, a = a }
  end
  return { r = 1, g = 1, b = 1, a = 1 }
end

local function copy_vec3(v)
  if type(v) == "table" then
    return {
      x = v.x or v[1] or 0,
      y = v.y or v[2] or 0,
      z = v.z or v[3] or 0,
    }
  end
  return { x = 0, y = 0, z = 0 }
end

-- ═══ 实体/位置 mock：GameObject/prefab 的宿主等价物 ═══
-- 不建 GameObject 中间层；只提供位置、显隐、距离查询等 headless 可断言的状态。
host.entity = {
  next_id = 1,
  by_id = {},
}

local function xz_sq(a, b)
  local dx = a.x - b.x
  local dz = a.z - b.z
  return dx * dx + dz * dz
end

local function vec3_sq(a, b)
  local dx = a.x - b.x
  local dy = a.y - b.y
  local dz = a.z - b.z
  return dx * dx + dy * dy + dz * dz
end

function host.entity.spawn(prefab, pos)
  local id = host.entity.next_id
  host.entity.next_id = host.entity.next_id + 1
  local e = {
    id = id,
    prefab = prefab,
    position = copy_vec3(pos),
    active = true,
    color = { r = 1, g = 1, b = 1, a = 1 },
    rotation = 0,
  }

  function e:set_position(p)
    self.position = copy_vec3(p)
  end

  function e:get_position()
    return self.position
  end

  function e:set_active(v)
    self.active = v
  end

  function e:is_active()
    return self.active
  end

  -- c 接受 {r,g,b,a} 或 {r=,g=,b=,a=}；缺省通道补 1。
  function e:set_color(c)
    self.color = copy_color(c)
  end

  function e:get_color()
    return self.color
  end

  -- XZ 平面朝向角（弧度）。
  function e:set_rotation(r)
    self.rotation = r
  end

  function e:get_rotation()
    return self.rotation
  end

  function e:destroy()
    host.entity.destroy(self)
  end

  host.entity.by_id[id] = e
  return e
end

function host.entity.destroy(e)
  if e and e.id then
    host.entity.by_id[e.id] = nil
  end
end

function host.entity.all()
  local list = {}
  for _, e in pairs(host.entity.by_id) do
    list[#list + 1] = e
  end
  return list
end

function host.entity.distance_sq(a, b)
  return vec3_sq(a.position, b.position)
end

function host.entity.distance(a, b)
  return math.sqrt(host.entity.distance_sq(a, b))
end

function host.entity.distance_xz_sq(a, b)
  return xz_sq(a.position, b.position)
end

function host.entity.distance_xz(a, b)
  return math.sqrt(host.entity.distance_xz_sq(a, b))
end

-- 返回与 center 在 XZ 平面重叠 radius 圆的实体，按距离近→远排序。
function host.entity.find_in_circle(center, radius)
  local c = copy_vec3(center)
  local r2 = radius * radius
  local hits = {}
  for _, e in pairs(host.entity.by_id) do
    if e.active then
      local d2 = xz_sq(c, e.position)
      if d2 < r2 then
        hits[#hits + 1] = { entity = e, dist_sq = d2 }
      end
    end
  end
  table.sort(hits, function(a, b) return a.dist_sq < b.dist_sq end)
  local result = {}
  for _, h in ipairs(hits) do
    result[#result + 1] = h.entity
  end
  return result
end

function host.entity.dump()
  local list = host.entity.all()
  table.sort(list, function(a, b) return a.id < b.id end)
  for _, e in ipairs(list) do
    local p = e.position
    local c = e.color
    print(("    entity #%d %s @ (%.2f,%.2f,%.2f) active=%s color=rgba(%.2f,%.2f,%.2f,%.2f) rotation=%.2f"):format(
      e.id, tostring(e.prefab), p.x, p.y, p.z, tostring(e.active),
      c.r, c.g, c.b, c.a, e.rotation))
  end
end

-- ═══ 输入信号 mock：headless 测试模拟玩家输入 ═══
-- 与上游 Input.GetMouseButtonDown / GetKeyDown / GetKey 对应，每 tick 轮询；
-- 实现见 input_mock.lua，tick 边界由外部驱动器调用 reset_frame() 清掉当帧
-- 按下状态。
host.input = input

-- 场景重载的 headless 等价物：清空本 mock 场景中的所有 EUI / 实体 / 输入状态。
-- Session:restart() 在拆树后调用它；真机部署时由宿主场景重载取代。
function host.reset_scene()
  eui.nodes = {}
  eui.order = {}
  eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
  host.input.set_mouse_world_point(nil)
end

return host
