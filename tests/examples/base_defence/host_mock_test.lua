local lu = require("luaunit")

TestBaseDefenceHostMock = {}

local host

function TestBaseDefenceHostMock:setUp()
  host = require("examples.base_defence.host_mock")
end

function TestBaseDefenceHostMock:tearDown()
  -- 每次测试后重置状态，避免用例间互相污染。
  -- 注意：host.time 经 __index 代理到底层 base_host，不要直接赋值 host.time，
  -- 否则会在 host 表上留下 shadow 值，导致后续测试读到旧值。
  host.eui.nodes = {}
  host.eui.order = {}
  host.eui.write_count = 0
  host.entity.by_id = {}
  host.entity.next_id = 1
  host.input._left_down = false
  host.input._right_down = false
  host.input._keys_down = {}
  host.input._keys_held = {}
  host.input._mouse_position = { x = 0, y = 0 }
  host.input._mouse_world = nil
  host.input._pointer_over_ui = false
  -- 重置底层 base_host 时间，避免跨测试时间漂移。
  require("examples.host_mock").time = 0
end

-- 底层 host_mock 的能力保持可用（函数委托）。
function TestBaseDefenceHostMock.test_reuses_base_host_facade()
  local base_host = require("examples.host_mock")
  lu.assertIs(host.SetTimeOut, base_host.SetTimeOut)
  lu.assertIs(host.register_trigger_event, base_host.register_trigger_event)
  lu.assertIs(host.run, base_host.run)
end

-- 事件队列仍由底层 base_host 驱动；本测试只断言自己的回调被触发。
function TestBaseDefenceHostMock.test_base_event_queue_still_works()
  local fired = false
  host.SetTimeOut(0.1, function() fired = true end)
  host.run(0.15)
  lu.assertTrue(fired)
  lu.assertEquals(require("examples.host_mock").time, 0.15)
end

-- ═══ EUI 状态 ═══

function TestBaseDefenceHostMock.test_eui_basic_text_and_visible()
  local n = host.eui.node("HUD/Label")
  lu.assertEquals(n.text, "")
  lu.assertTrue(n.visible)
  n:set_text("hello")
  lu.assertEquals(n.text, "hello")
  lu.assertEquals(host.eui.write_count, 1)
  n:set_visible(false)
  lu.assertFalse(n.visible)
  lu.assertEquals(host.eui.write_count, 2)
end

function TestBaseDefenceHostMock.test_eui_color_for_hit_flash()
  local n = host.eui.node("Unit/Icon")
  n:set_color({ 1, 0, 0, 1 })
  lu.assertEquals(n.color.r, 1)
  lu.assertEquals(n.color.g, 0)
  lu.assertEquals(n.color.b, 0)
  lu.assertEquals(n.color.a, 1)
  lu.assertEquals(host.eui.write_count, 1)

  n:set_color({ r = 0, g = 1, b = 0, a = 0.5 })
  lu.assertEquals(n.color.g, 1)
  lu.assertEquals(n.color.a, 0.5)
  lu.assertEquals(host.eui.write_count, 2)
end

function TestBaseDefenceHostMock.test_eui_fill_for_health_bar()
  local n = host.eui.node("HUD/HealthBar")
  lu.assertEquals(n.fill, 1)
  n:set_fill(0.4)
  lu.assertEquals(n.fill, 0.4)
  lu.assertEquals(host.eui.write_count, 1)
end

function TestBaseDefenceHostMock.test_eui_ring_and_line_shapes()
  local ring = host.eui.node("Coverage/Turret")
  ring:set_ring({ x = 1, y = 0, z = 2 }, 3)
  lu.assertEquals(ring.shape.type, "ring")
  lu.assertEquals(ring.shape.center.x, 1)
  lu.assertEquals(ring.shape.center.z, 2)
  lu.assertEquals(ring.shape.radius, 3)

  local line = host.eui.node("Link/A->B")
  line:set_line({ x = 0, y = 0, z = 0 }, { x = 10, y = 0, z = 10 })
  lu.assertEquals(line.shape.type, "line")
  lu.assertEquals(line.shape.to.x, 10)
  lu.assertEquals(line.shape.to.z, 10)

  lu.assertEquals(host.eui.write_count, 2)
end

function TestBaseDefenceHostMock.test_eui_destroy()
  local a = host.eui.node("A")
  local b = host.eui.node("B")
  host.eui.destroy(a)
  lu.assertNil(host.eui.nodes["A"])
  lu.assertNotNil(host.eui.nodes["B"])
  lu.assertEquals(#host.eui.order, 1)
  lu.assertEquals(host.eui.order[1], "B")
end

-- ═══ 实体生命周期与位置 ═══

function TestBaseDefenceHostMock.test_entity_spawn_and_fields()
  local e = host.entity.spawn("TurretBuilding", { x = 1, y = 0, z = 2 })
  lu.assertNotNil(e.id)
  lu.assertEquals(e.prefab, "TurretBuilding")
  lu.assertEquals(e.position.x, 1)
  lu.assertEquals(e.position.z, 2)
  lu.assertTrue(e:is_active())
  lu.assertEquals(#host.entity.all(), 1)
end

function TestBaseDefenceHostMock.test_entity_position_updates()
  local e = host.entity.spawn("Enemy-1", { x = 0, y = 0, z = 0 })
  e:set_position({ x = 5, y = 1, z = 5 })
  local p = e:get_position()
  lu.assertEquals(p.x, 5)
  lu.assertEquals(p.y, 1)
  lu.assertEquals(p.z, 5)
end

function TestBaseDefenceHostMock.test_entity_active_and_destroy()
  local e = host.entity.spawn("CoreBuilding", { x = 0, y = 0, z = 0 })
  e:set_active(false)
  lu.assertFalse(e:is_active())
  e:destroy()
  lu.assertEquals(#host.entity.all(), 0)
end

function TestBaseDefenceHostMock.test_entity_color_defaults_and_updates()
  local e = host.entity.spawn("Building", { x = 0, y = 0, z = 0 })
  lu.assertEquals(e:get_color(), { r = 1, g = 1, b = 1, a = 1 })

  e:set_color({ 1, 0, 0, 1 })
  lu.assertEquals(e:get_color(), { r = 1, g = 0, b = 0, a = 1 })

  e:set_color({ r = 0, g = 1, b = 0, a = 0.5 })
  lu.assertEquals(e:get_color(), { r = 0, g = 1, b = 0, a = 0.5 })
end

function TestBaseDefenceHostMock.test_entity_rotation_defaults_and_updates()
  local e = host.entity.spawn("Turret", { x = 0, y = 0, z = 0 })
  lu.assertEquals(e:get_rotation(), 0)

  e:set_rotation(math.pi / 2)
  lu.assertEquals(e:get_rotation(), math.pi / 2)
end

function TestBaseDefenceHostMock.test_entity_distance()
  local a = host.entity.spawn("A", { x = 0, y = 0, z = 0 })
  local b = host.entity.spawn("B", { x = 3, y = 4, z = 0 })
  lu.assertEquals(host.entity.distance(a, b), 5)
  lu.assertEquals(host.entity.distance_sq(a, b), 25)
  lu.assertEquals(host.entity.distance_xz(a, b), 3)
  lu.assertEquals(host.entity.distance_xz_sq(a, b), 9)
end

function TestBaseDefenceHostMock.test_entity_find_in_circle()
  local a = host.entity.spawn("A", { x = 0, y = 0, z = 0 })
  local b = host.entity.spawn("B", { x = 2, y = 0, z = 0 })
  local c = host.entity.spawn("C", { x = 5, y = 0, z = 0 })
  local found = host.entity.find_in_circle({ x = 0, y = 0, z = 0 }, 3)
  lu.assertEquals(#found, 2)
  lu.assertIs(found[1], a)
  lu.assertIs(found[2], b)

  c:set_active(false)
  found = host.entity.find_in_circle({ x = 0, y = 0, z = 0 }, 10)
  lu.assertEquals(#found, 2)
end

-- ═══ 输入信号 ═══

function TestBaseDefenceHostMock.test_input_left_click()
  host.input.click_left({ x = 10, y = 0, z = 20 })
  lu.assertTrue(host.input.get_mouse_button_down(0))
  lu.assertFalse(host.input.get_mouse_button_down(1))
  local p = host.input.get_mouse_world_point()
  lu.assertEquals(p.x, 10)
  lu.assertEquals(p.z, 20)

  host.input.reset_frame()
  lu.assertFalse(host.input.get_mouse_button_down(0))
  -- world point 在 reset 后保留，便于本帧内多次查询。
  lu.assertNotNil(host.input.get_mouse_world_point())
end

function TestBaseDefenceHostMock.test_input_right_click_cancels()
  host.input.click_right({ x = 1, y = 0, z = 1 })
  lu.assertTrue(host.input.get_mouse_button_down(1))
  host.input.reset_frame()
  lu.assertFalse(host.input.get_mouse_button_down(1))
end

function TestBaseDefenceHostMock.test_input_keys()
  host.input.key_down("w")
  lu.assertTrue(host.input.get_key_down("w"))
  lu.assertTrue(host.input.get_key("w"))
  host.input.reset_frame()
  lu.assertFalse(host.input.get_key_down("w"))
  lu.assertTrue(host.input.get_key("w"))

  host.input.key_up("w")
  lu.assertFalse(host.input.get_key("w"))
end

function TestBaseDefenceHostMock.test_input_mouse_and_ui_state()
  host.input.set_mouse_position({ x = 100, y = 200 })
  local mp = host.input.get_mouse_position()
  lu.assertEquals(mp.x, 100)
  lu.assertEquals(mp.y, 200)

  host.input.set_pointer_over_ui(true)
  lu.assertTrue(host.input.is_pointer_over_ui())
end

function TestBaseDefenceHostMock.test_reset_scene_clears_eui_entities_and_input()
  host.eui.node("HUD/Mode")
  host.entity.spawn("Enemy-1", { x = 1, y = 0, z = 1 })
  host.input.key_down("escape")
  host.input.click_left({ x = 2, y = 0, z = 2 })

  host.reset_scene()

  lu.assertEquals(next(host.eui.nodes), nil)
  lu.assertEquals(#host.eui.order, 0)
  lu.assertEquals(host.eui.write_count, 0)
  lu.assertEquals(host.entity.next_id, 1)
  lu.assertEquals(#host.entity.all(), 0)
  lu.assertFalse(host.input.get_key_down("escape"))
  lu.assertFalse(host.input.get_mouse_button_down(0))
  lu.assertNil(host.input.get_mouse_world_point())
end

-- ═══ 与 Spoke 树集成：确保 host_mock 不破坏 runtime 加载 ═══

function TestBaseDefenceHostMock.test_runtime_loads_alongside_host_mock()
  local spoke = require("src.spoke")
  lu.assertNotNil(spoke.State)
  lu.assertNotNil(spoke.Effect)
  local s = spoke.State.new("x", 0)
  local got
  local tree = spoke.SpokeTree.spawn("test", spoke.Effect.new("test", function(b)
    b:effect(function(sb) got = sb:d(s) end)
  end))
  lu.assertNotNil(tree)
  s:set(7)
  lu.assertEquals(got, 7)
  tree:dispose()
end
