-- Recipe：Manual 树 + 帧节拍（ADR 0004 保留场景）。
--
-- 默认范式是 Auto（见 eui_hud / multiplayer_room）。这个示例覆盖 Manual
-- 帧节拍的正式保留场景之一：**高频写入合并**——拖拽、进度动画这类源
-- 在一帧内会写同一个状态很多次，Auto 会每写一次渲染一次；Manual 树把
-- 渲染合并到帧边界，一帧只渲染一次。
--
-- 另外两个保留场景本例不展开：大计算分帧（上游 Manual 的原始用途，
-- 用 tree:tick() 每次只推进一步）、调试单步。
--
-- 运行（repo 根目录）：lua5.4 examples/frame_pacing.lua

package.path = "./?.lua;./?/init.lua;" .. package.path

local spoke = require("src.spoke")
local host = require("examples.host_mock")
local eui = host.eui

-- ═══ 可复制片段：userland 帧驱动器（不进核心库，核心保持零宿主依赖）═══
-- 真实宿主里把 host.register_trigger_event 一行换成：
--   LuaAPI.global_register_trigger_event({EVENT.REPEAT_TIMEOUT, interval}, pump)
local frame_driver = { trees = {} }

function frame_driver.drive(tree)
  frame_driver.trees[#frame_driver.trees + 1] = tree
end

function frame_driver.start(interval)
  host.register_trigger_event({ host.EVENT.REPEAT_TIMEOUT, interval }, function()
    for _, tree in ipairs(frame_driver.trees) do
      if tree:has_pending() then tree:flush() end
    end
  end)
end
-- ═══ 片段结束 ═══

local progress_label = eui.node("HUD/ProgressBar")

-- 拖拽进度：源每 0.02s 写一次（一帧 0.1s 内写 5 次）。
local progress = spoke.State.new("progress", 0)

local bar = spoke.Effect.new("ProgressBar", function(s)
  s:effect(function(s)
    progress_label:set_text(("进度 %d%%"):format(s:d(progress)))
  end)
end)

-- Manual 树：写入只排队，渲染发生在帧驱动器的 flush 里。
local tree = spoke.SpokeTree.spawn_manual("bar-tree", bar)
frame_driver.drive(tree)
-- spawn 只同步跑 root Init，Effect 块等首个 Tick——先 flush 一次完成挂载。
tree:flush()

frame_driver.start(0.1)

-- 模拟 0.3s 的拖拽：15 次写入。
local dragged = 0
local function drag_step()
  dragged = dragged + 1
  progress:set(dragged * 100 // 15)
  if dragged < 15 then host.SetTimeOut(0.02, drag_step) end
end
host.SetTimeOut(0.02, drag_step)

host.register_trigger_event({ host.EVENT.REPEAT_TIMEOUT, 0.1 }, function()
  host.log("帧末 EUI 状态（累计写入 %d 次）：", eui.write_count)
  eui.dump()
end)

host.run(0.4)
host.log("结束。15 次状态写入只产生 %d 次 EUI 写入；tree.fault = %s",
  eui.write_count, tostring(tree.fault))
