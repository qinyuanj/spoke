-- 示例：EUI 节点树 HUD（Auto-first 范式，ADR 0004）。
--
--   - State（血量/蓝量）变了，Effect 同步把值写进 EUI 文本节点
--   - Memo 派生"低血量"标记，Phase 控制警告节点的挂载/卸载
--   - Dock 管理动态 buff 图标：宿主事件在任意时刻 call/drop
--   - Auto 树：状态写入 → SpokeRuntime 同步排空 → EUI 在事件回调返回前已更新
--   - 一次事件要写多个状态时，用 SpokeRuntime.batch 合并成一次 flush
--
-- 运行（repo 根目录）：lua5.4 examples/eui_hud.lua

package.path = "./?.lua;./?/init.lua;" .. package.path

local spoke = require("src.spoke")
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime") -- 深 require：batch
local host = require("examples.host_mock")
local eui = host.eui

-- ── EUI 节点树（宿主侧已有，这里 mock）────────────────────────────
local hp_label = eui.node("HUD/HealthLabel")
local mp_label = eui.node("HUD/ManaLabel")
local status_label = eui.node("HUD/StatusLabel")
local warning = eui.node("HUD/LowHpWarning")
warning:set_text("!! 血量过低 !!")
warning:set_visible(false)

-- ── 游戏状态（普通模块级 State）───────────────────────────────────
local health = spoke.State.new("health", 100)
local mana = spoke.State.new("mana", 50)

-- ── HUD 树 ───────────────────────────────────────────────────────
-- 组合原语（effect/memo/phase/dock）挂在 EffectBuilder 上，所以根用
-- 一个 Effect 当组合作用域：它的块只在挂载时跑一次，负责搭出子结构。
local buff_dock -- 宿主事件要在任意时刻操作 Dock，闭包捕获（spec 5.4 的推荐姿势）

local hud = spoke.Effect.new("HUD", function(s)
  -- 血量/蓝量 → EUI 文本。s:d 声明动态依赖，值变了对应 effect 重跑。
  s:effect(function(s)
    hp_label:set_text(("HP %d"):format(s:d(health)))
  end)
  s:effect(function(s)
    mp_label:set_text(("MP %d"):format(s:d(mana)))
  end)
  -- 同时读两个状态的 effect：演示 batch 的合并收益。
  s:effect(function(s)
    status_label:set_text(("状态 HP %d / MP %d"):format(s:d(health), s:d(mana)))
  end)

  -- 低血量警告：Memo 派生布尔信号，Phase 为 true 才挂载块。
  local low_hp = s:memo(function(s) return s:d(health) < 30 end)
  s:phase(low_hp, function(s)
    warning:set_visible(true)
    s:on_cleanup(function() warning:set_visible(false) end)
  end)

  -- buff 栏：Dock 持有动态子 epoch，宿主事件在任意时刻 call/drop。
  -- 捕获到闭包里：Dock.call/drop 在 Init/Tick 窗口外合法，builder 不合法。
  buff_dock = s:dock("buffs")
end)

local function spawn_buff(id, label)
  buff_dock:call(id, spoke.LambdaEpoch.new("Buff:" .. id, function(s)
    local icon = eui.node("HUD/BuffBar/" .. id)
    icon:set_text(label)
    s:on_cleanup(function() eui.destroy(icon) end)
  end))
end

-- ── spawn：Auto 树调度即排空，spawn 返回时初始渲染已完成 ──────────
local tree = spoke.SpokeTree.spawn("hud-tree", hud)
host.log("spawn 完成，初始渲染已同步落地")
eui.dump()

-- ── 宿主事件（真实场景里是战斗系统回调）。每个事件里写了什么，回调
--    返回前 EUI 就已经是什么。─────────────────────────────────────
host.SetTimeOut(0.05, function()
  host.log("[event] 受击 -40")
  health:update(function(h) return h - 40 end)
  eui.dump()
end)
host.SetTimeOut(0.15, function()
  host.log("[event] 获得 buff: speed")
  spawn_buff("speed", "移速↑")
  eui.dump()
end)
host.SetTimeOut(0.25, function()
  host.log("[event] 受击 -50（进入低血量）")
  health:update(function(h) return h - 50 end)
  eui.dump()
end)
host.SetTimeOut(0.35, function()
  -- 一个事件写多个状态：StatusLabel 同时依赖两者，不 batch 会被
  -- 重跑两次（写两次 EUI）；batch 后整个事件只 flush 一次、写一次。
  -- 这是 monopoly visual_hold 攒批需求的 spoke-lua 对应物。
  host.log("[event] 受击 -20 且耗蓝 -30（batch 合并）")
  local before = eui.write_count
  SpokeRuntime.batch(function()
    health:update(function(h) return math.max(h - 20, 0) end)
    mana:update(function(m) return m - 30 end)
  end)
  host.log("  本次事件 EUI 写入 %d 次（不 batch 则为 4 次，StatusLabel 重复写）", eui.write_count - before)
  eui.dump()
end)
host.SetTimeOut(0.45, function()
  host.log("[event] buff 到期: speed")
  buff_dock:drop("speed")
  eui.dump()
end)

host.run(0.5)
host.log("结束。tree.fault = %s", tostring(tree.fault))
