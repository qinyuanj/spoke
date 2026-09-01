-- 示例：多人 role 房间（Auto-first 范式，ADR 0004）。
--
--   - Dock 管理动态玩家子 epoch：join/leave 宿主事件在任意时刻 call/drop
--   - 结构事件（join/leave）不改变任何分数，值依赖不会触发重跑——
--     结构变化走静态 Trigger，值变化走 s:d 动态依赖
--   - Memo 派生排行榜，等值重算不下传
--   - Auto 树：事件回调返回前渲染已完成
--
-- 运行（repo 根目录）：lua5.4 examples/multiplayer_room.lua

package.path = "./?.lua;./?/init.lua;" .. package.path

local spoke = require("src.spoke")
local host = require("examples.host_mock")
local eui = host.eui

local roster_label = eui.node("Room/RosterList")
local board_label = eui.node("Room/Leaderboard")

-- ── 房间树 ───────────────────────────────────────────────────────
-- players 表是普通 Lua 状态（模块级），spoke 树只负责渲染与派生。
local players = {} -- id -> { name=, role=, score=State }

local roster_changed = spoke.Trigger.new("roster_changed")

local player_dock -- 宿主事件要在任意时刻 call/drop，闭包捕获

local function sorted_ids(t)
  local ids = {}
  for id in pairs(t) do ids[#ids + 1] = id end
  table.sort(ids)
  return ids
end

local room = spoke.Effect.new("Room", function(s)
  player_dock = s:dock("players")

  -- 名册渲染：静态订阅 roster_changed（join/leave），动态订阅每个分数。
  -- 按 id 顺序读，读序即依赖槽位，join/leave 后槽位自动增删。
  s:effect(function(s)
    local lines = {}
    for _, id in ipairs(sorted_ids(players)) do
      local p = players[id]
      lines[#lines + 1] = ("%s [%s] %d分"):format(p.name, p.role, s:d(p.score))
    end
    roster_label:set_text(#lines > 0 and table.concat(lines, " | ") or "(空房间)")
  end, { roster_changed })

  -- 排行榜：派生值，按分数降序拼名字；分数没变就不通知下游。
  local board = s:memo(function(s)
    local rows = {}
    for _, id in ipairs(sorted_ids(players)) do
      local p = players[id]
      rows[#rows + 1] = { name = p.name, score = s:d(p.score) }
    end
    table.sort(rows, function(a, b) return a.score > b.score end)
    local names = {}
    for i, r in ipairs(rows) do names[i] = r.name end
    return table.concat(names, " > ")
  end, { roster_changed })
  s:effect(function(s)
    board_label:set_text("排行: " .. s:d(board))
  end)
end)

-- ── 宿主事件处理（真实宿主：register_trigger_event 的自定义事件）──
local function on_player_joined(id, name, role)
  players[id] = { name = name, role = role, score = spoke.State.new("score:" .. id, 0) }
  local score = players[id].score
  player_dock:call(id, spoke.LambdaEpoch.new("Player:" .. id, function(s)
    host.log("  [tree] %s(%s) 挂载", name, role)
    s:export("score", score)
    s:on_cleanup(function() host.log("  [tree] %s 卸载", name) end)
  end))
  roster_changed:invoke()
end

local function on_player_left(id)
  player_dock:drop(id)
  players[id] = nil
  roster_changed:invoke()
end

-- ── spawn：Auto 树调度即排空，spawn 返回时挂载已完成 ──────────────
local tree = spoke.SpokeTree.spawn("room-tree", room)
host.log("spawn 完成，初始渲染已同步落地")
eui.dump()

-- ── 脚本化的多人事件流 ───────────────────────────────────────────
host.SetTimeOut(0.05, function()
  host.log("[event] 玩家加入: 阿黄(seeker)")
  on_player_joined("p1", "阿黄", "seeker")
  eui.dump()
end)
host.SetTimeOut(0.15, function()
  host.log("[event] 玩家加入: 阿蓝(hider)")
  on_player_joined("p2", "阿蓝", "hider")
  eui.dump()
end)
host.SetTimeOut(0.25, function()
  host.log("[event] 阿黄 +10分")
  players.p1.score:update(function(v) return v + 10 end)
  eui.dump()
end)
host.SetTimeOut(0.35, function()
  host.log("[event] 玩家加入: 阿绿(hider)；阿蓝 +5分")
  on_player_joined("p3", "阿绿", "hider")
  players.p2.score:update(function(v) return v + 5 end)
  eui.dump()
end)
host.SetTimeOut(0.55, function()
  host.log("[event] 阿蓝离开")
  on_player_left("p2")
  eui.dump()
end)
host.SetTimeOut(0.65, function()
  host.log("[event] 阿绿 +20分（反超）")
  players.p3.score:update(function(v) return v + 20 end)
  eui.dump()
end)

host.run(0.7)
host.log("结束。tree.fault = %s", tostring(tree.fault))
