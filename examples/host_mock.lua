-- 本机演示 harness：让 examples/ 可以在开发机上用 lua5.4 直接跑。
-- **不是库的一部分，也不要搬进宿主**——它只是宿主面的最小模拟，真实语义
-- 依据见 research/host-tick-facts 分支上的 docs/research/host-tick-facts.md
-- （该文档只存在于那个分支，main 分支不包含）。
--
-- 模拟的宿主面：
--   SetTimeOut(delay, fn)                        一次性延迟回调（call_delay_time）
--   register_trigger_event({EVENT.REPEAT_TIMEOUT, delay}, fn)
--                                                周期性计时器事件（唯一的重复 tick 原语）
--   EUI 节点树                                    节点按路径寻址，set_text / set_visible
--
-- 宿主是单线程同步事件队列：所有回调按虚拟时间顺序依次触发，回调里不会再
-- 入回调。host.run(t) 把事件队列泵到时刻 t。

local host = {}

host.time = 0
host.EVENT = { REPEAT_TIMEOUT = "REPEAT_TIMEOUT" }

local queue = {}
local seq = 0

local function schedule(delay, fn)
  seq = seq + 1
  queue[#queue + 1] = { time = host.time + delay, fn = fn, seq = seq }
end

host.SetTimeOut = schedule

-- 对应 LuaAPI.global_register_trigger_event；示例只用到 REPEAT_TIMEOUT。
function host.register_trigger_event(spec, fn)
  local event, interval = spec[1], spec[2]
  assert(event == host.EVENT.REPEAT_TIMEOUT, "mock 只实现了 REPEAT_TIMEOUT")
  local function fire()
    fn()
    schedule(interval, fire)
  end
  schedule(interval, fire)
end

-- 测试/重开局用：清空事件队列、seq 归零、时钟归零。
-- queue 与 seq 是模块私有 upvalue，只能在这里访问，所以 reset 必须定义在模块内。
function host.reset()
  queue = {}
  seq = 0
  host.time = 0
end

function host.run(until_time)
  while true do
    local best, best_i
    for i, ev in ipairs(queue) do
      if not best or ev.time < best.time or (ev.time == best.time and ev.seq < best.seq) then
        best, best_i = ev, i
      end
    end
    if not best or best.time > until_time then break end
    table.remove(queue, best_i)
    host.time = best.time
    best.fn()
  end
  host.time = until_time
end

-- Mock EUI：节点按路径创建；write_count 统计写入次数（演示攒批效果用）；
-- dump() 打印整棵树当前状态。
local eui = { nodes = {}, order = {}, write_count = 0 }

function eui.node(path)
  assert(not eui.nodes[path], "节点已存在: " .. path)
  local n = { path = path, text = "", visible = true }
  function n:set_text(t)
    self.text = t
    eui.write_count = eui.write_count + 1
  end
  function n:set_visible(v)
    self.visible = v
    eui.write_count = eui.write_count + 1
  end
  eui.nodes[path] = n
  eui.order[#eui.order + 1] = path
  return n
end

function eui.destroy(node)
  eui.nodes[node.path] = nil
  for i, p in ipairs(eui.order) do
    if p == node.path then table.remove(eui.order, i) break end
  end
end

function eui.dump()
  for _, path in ipairs(eui.order) do
    local n = eui.nodes[path]
    if n.visible then
      print(("    %s = %q"):format(path, n.text))
    else
      print(("    %s = (hidden)"):format(path))
    end
  end
end

host.eui = eui

function host.log(fmt, ...)
  print(("[t=%.2f] " .. fmt):format(host.time, ...))
end

return host
