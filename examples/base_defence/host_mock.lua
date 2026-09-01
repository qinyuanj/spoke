-- 05_BaseDefence 本机演示 harness：在 examples.host_mock 之上扩展宿主面，
-- 只增加该示例需要的能力（EUI 颜色/环/线、实体位置、输入信号）。
-- 不修改底层 host_mock，真实语义见 docs/adr/0006-base-defence-coroutine-via-lua-coroutines.md。

local base_host = require("examples.host_mock")

local host = {}
setmetatable(host, { __index = base_host })

-- ═══ EUI 扩展：保留 set_text/set_visible，新增颜色、覆盖环、连线 ═══
-- 命中闪烁 → 节点变色；覆盖圈/电力线用 EUI ring/line 状态表达，便于无头断言。
host.eui = {
  nodes = {},
  order = {},
  write_count = 0,
}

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

function host.eui.node(path)
  assert(not host.eui.nodes[path], "节点已存在: " .. path)
  local n = {
    path = path,
    text = "",
    visible = true,
    color = { r = 1, g = 1, b = 1, a = 1 },
    shape = nil,
    fill = 1,
  }

  function n:set_text(t)
    self.text = t
    host.eui.write_count = host.eui.write_count + 1
  end

  -- 血条填充比例（0..1，宿主 HealthBar 图片 scale 的等价物）。
  function n:set_fill(f)
    self.fill = f
    host.eui.write_count = host.eui.write_count + 1
  end

  function n:set_visible(v)
    self.visible = v
    host.eui.write_count = host.eui.write_count + 1
  end

  -- 节点整体颜色（命中闪烁等）。c 接受 {r,g,b,a} 或 {r=,g=,b=,a=}。
  function n:set_color(c)
    self.color = copy_color(c)
    host.eui.write_count = host.eui.write_count + 1
  end

  -- 覆盖圈：headless 里用 EUI ring 状态代替像素渲染。
  function n:set_ring(center, radius)
    self.shape = { type = "ring", center = copy_vec3(center), radius = radius }
    host.eui.write_count = host.eui.write_count + 1
  end

  -- 连线：电力线 / 炮塔光束等。
  function n:set_line(from, to)
    self.shape = { type = "line", from = copy_vec3(from), to = copy_vec3(to) }
    host.eui.write_count = host.eui.write_count + 1
  end

  host.eui.nodes[path] = n
  host.eui.order[#host.eui.order + 1] = path
  return n
end

function host.eui.destroy(node)
  host.eui.nodes[node.path] = nil
  for i, p in ipairs(host.eui.order) do
    if p == node.path then
      table.remove(host.eui.order, i)
      break
    end
  end
end

function host.eui.dump()
  for _, path in ipairs(host.eui.order) do
    local n = host.eui.nodes[path]
    local extra = ""
    if n.shape then
      if n.shape.type == "ring" then
        extra = (" ring=(%.1f,%.1f,%.1f) r=%.1f"):format(
          n.shape.center.x, n.shape.center.y, n.shape.center.z, n.shape.radius)
      elseif n.shape.type == "line" then
        extra = (" line=(%.1f,%.1f,%.1f)->(%.1f,%.1f,%.1f)"):format(
          n.shape.from.x, n.shape.from.y, n.shape.from.z,
          n.shape.to.x, n.shape.to.y, n.shape.to.z)
      end
    end
    local c = n.color
    local color_str = (" rgba(%.2f,%.2f,%.2f,%.2f)"):format(c.r, c.g, c.b, c.a)
    local fill_str = n.fill ~= 1 and (" fill=%.2f"):format(n.fill) or ""
    if n.visible then
      print(("    %s = %q%s%s%s"):format(path, n.text, color_str, fill_str, extra))
    else
      print(("    %s = (hidden)%s%s%s"):format(path, color_str, fill_str, extra))
    end
  end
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
-- 与上游 Input.GetMouseButtonDown / GetKeyDown / GetKey 对应，每 tick 轮询。
-- tick 边界由外部驱动器调用 reset_frame() 清掉当帧按下状态。
host.input = {
  _left_down = false,
  _right_down = false,
  _keys_down = {},
  _keys_held = {},
  _mouse_position = { x = 0, y = 0 },
  _mouse_world = nil,
  _pointer_over_ui = false,
}

function host.input.click_left(world_pos)
  host.input._left_down = true
  host.input._mouse_world = world_pos and copy_vec3(world_pos) or nil
end

function host.input.click_right(world_pos)
  host.input._right_down = true
  host.input._mouse_world = world_pos and copy_vec3(world_pos) or nil
end

function host.input.key_down(key)
  host.input._keys_down[key] = true
  host.input._keys_held[key] = true
end

function host.input.key_up(key)
  host.input._keys_down[key] = nil
  host.input._keys_held[key] = nil
end

function host.input.set_mouse_position(pos)
  host.input._mouse_position = { x = pos.x or pos[1] or 0, y = pos.y or pos[2] or 0 }
end

function host.input.set_mouse_world_point(pos)
  host.input._mouse_world = pos and copy_vec3(pos) or nil
end

function host.input.set_pointer_over_ui(over)
  host.input._pointer_over_ui = over
end

function host.input.get_mouse_button_down(button)
  if button == 0 then return host.input._left_down end
  if button == 1 then return host.input._right_down end
  return false
end

function host.input.get_key_down(key)
  return host.input._keys_down[key] == true
end

function host.input.get_key(key)
  return host.input._keys_held[key] == true
end

function host.input.get_mouse_position()
  return host.input._mouse_position
end

function host.input.get_mouse_world_point()
  return host.input._mouse_world
end

function host.input.is_pointer_over_ui()
  return host.input._pointer_over_ui
end

-- 每帧调用一次，模拟 Input 的“按下只持续一帧”。
function host.input.reset_frame()
  host.input._left_down = false
  host.input._right_down = false
  host.input._keys_down = {}
end

function host.input.dump()
  print(("    left_down=%s right_down=%s over_ui=%s mouse=(%d,%d) world=%s"):format(
    tostring(host.input._left_down),
    tostring(host.input._right_down),
    tostring(host.input._pointer_over_ui),
    host.input._mouse_position.x, host.input._mouse_position.y,
    host.input._mouse_world and ("(%.1f,%.1f,%.1f)"):format(
      host.input._mouse_world.x, host.input._mouse_world.y, host.input._mouse_world.z) or "nil"))
  local held = {}
  for k, _ in pairs(host.input._keys_held) do
    held[#held + 1] = k
  end
  table.sort(held)
  if #held > 0 then
    print("    held keys: " .. table.concat(held, ", "))
  end
end

-- 场景重载的 headless 等价物：清空本 mock 场景中的所有 EUI / 实体 / 输入状态。
-- Session:restart() 在拆树后调用它；真机部署时由宿主场景重载取代。
function host.reset_scene()
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.next_id = 1
  host.entity.by_id = {}
  host.input.reset_frame()
  host.input.set_mouse_world_point(nil)
end

return host
