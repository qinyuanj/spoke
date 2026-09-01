-- 05_BaseDefence 本机演示 harness：EUI 节点树 mock。
--
-- 在 examples.host_mock 纯 set_text/set_visible 的节点树之上扩展该示例需要
-- 的 EUI 能力：节点整体颜色、覆盖环、连线（ring/line 状态表达，便于无头
-- 断言）。由 examples.base_defence.host_mock 组装进 host.eui；真机适配器
-- 只需实现 eui.node() / eui.destroy()，无需复刻本 mock 的 nodes 映射表。

local eui = {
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

function eui.node(path)
  assert(not eui.nodes[path], "节点已存在: " .. path)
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
    eui.write_count = eui.write_count + 1
  end

  -- 血条填充比例（0..1，宿主 HealthBar 图片 scale 的等价物）。
  function n:set_fill(f)
    self.fill = f
    eui.write_count = eui.write_count + 1
  end

  function n:set_visible(v)
    self.visible = v
    eui.write_count = eui.write_count + 1
  end

  -- 节点整体颜色（命中闪烁等）。c 接受 {r,g,b,a} 或 {r=,g=,b=,a=}。
  function n:set_color(c)
    self.color = copy_color(c)
    eui.write_count = eui.write_count + 1
  end

  -- 覆盖圈：headless 里用 EUI ring 状态代替像素渲染。
  function n:set_ring(center, radius)
    self.shape = { type = "ring", center = copy_vec3(center), radius = radius }
    eui.write_count = eui.write_count + 1
  end

  -- 连线：电力线 / 炮塔光束等。
  function n:set_line(from, to)
    self.shape = { type = "line", from = copy_vec3(from), to = copy_vec3(to) }
    eui.write_count = eui.write_count + 1
  end

  eui.nodes[path] = n
  eui.order[#eui.order + 1] = path
  return n
end

function eui.destroy(node)
  eui.nodes[node.path] = nil
  for i, p in ipairs(eui.order) do
    if p == node.path then
      table.remove(eui.order, i)
      break
    end
  end
end

function eui.dump()
  for _, path in ipairs(eui.order) do
    local n = eui.nodes[path]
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

return eui
