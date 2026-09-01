-- 05_BaseDefence 本机演示 harness：输入信号 mock。
--
-- headless 测试模拟玩家输入；与上游 Input.GetMouseButtonDown / GetKeyDown /
-- GetKey 对应，每 tick 轮询。由 examples.base_defence.host_mock 组装进
-- host.input；tick 边界由外部驱动器调用 reset_frame() 清掉当帧按下状态。

local input = {
  _left_down = false,
  _right_down = false,
  _keys_down = {},
  _keys_held = {},
  _mouse_position = { x = 0, y = 0 },
  _mouse_world = nil,
  _pointer_over_ui = false,
}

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

function input.click_left(world_pos)
  input._left_down = true
  input._mouse_world = world_pos and copy_vec3(world_pos) or nil
end

function input.click_right(world_pos)
  input._right_down = true
  input._mouse_world = world_pos and copy_vec3(world_pos) or nil
end

function input.key_down(key)
  input._keys_down[key] = true
  input._keys_held[key] = true
end

function input.key_up(key)
  input._keys_down[key] = nil
  input._keys_held[key] = nil
end

function input.set_mouse_position(pos)
  input._mouse_position = { x = pos.x or pos[1] or 0, y = pos.y or pos[2] or 0 }
end

function input.set_mouse_world_point(pos)
  input._mouse_world = pos and copy_vec3(pos) or nil
end

function input.set_pointer_over_ui(over)
  input._pointer_over_ui = over
end

function input.get_mouse_button_down(button)
  if button == 0 then return input._left_down end
  if button == 1 then return input._right_down end
  return false
end

function input.get_key_down(key)
  return input._keys_down[key] == true
end

function input.get_key(key)
  return input._keys_held[key] == true
end

function input.get_mouse_position()
  return input._mouse_position
end

function input.get_mouse_world_point()
  return input._mouse_world
end

function input.is_pointer_over_ui()
  return input._pointer_over_ui
end

-- 每帧调用一次，模拟 Input 的“按下只持续一帧”。
function input.reset_frame()
  input._left_down = false
  input._right_down = false
  input._keys_down = {}
end

function input.dump()
  print(("    left_down=%s right_down=%s over_ui=%s mouse=(%d,%d) world=%s"):format(
    tostring(input._left_down),
    tostring(input._right_down),
    tostring(input._pointer_over_ui),
    input._mouse_position.x, input._mouse_position.y,
    input._mouse_world and ("(%.1f,%.1f,%.1f)"):format(
      input._mouse_world.x, input._mouse_world.y, input._mouse_world.z) or "nil"))
  local held = {}
  for k, _ in pairs(input._keys_held) do
    held[#held + 1] = k
  end
  table.sort(held)
  if #held > 0 then
    print("    held keys: " .. table.concat(held, ", "))
  end
end

return input
