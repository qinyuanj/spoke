-- 05_BaseDefence 游戏状态中心
--
-- 职责：维护全局模式、金钱、采集速率以及 Core（宿主实体 + Health）。
-- 对应上游 GameState.cs 的 Init 语义：进入 Playing 时重置金钱；Playing 期间
-- Core 死亡则进入 GameOver。胜利判定由组合根负责，不放在本模块。
-- 碰撞区、资源、相机等后续 ticket 的内容在此不实现。

local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local State = spoke.State
local Memo = spoke.Memo
local Phase = spoke.Phase
local Health = require("examples.base_defence.health")

local host_default = require("examples.base_defence.host_mock")

local GameState = Epoch.extend("GameState", {
  constructor = function(self, config)
    self._config = config or {}
  end,

  init = function(self, s)
    local config = self._config
    local host = config.host or host_default
    local start_money = config.start_money or 100
    local core_max_hp = config.core_max_hp or 50
    local core_position = config.core_position or { x = 0, y = 0, z = 0 }
    local dimensions = config.dimensions or { x = 40, z = 40 }

    self.mode = State.new("Pregame")
    self.money = State.new(0)
    self.collect_rate = State.new(0)

    local core_entity = host.entity.spawn("Core", core_position)
    local core_health = Health.attach(s, { max_hp = core_max_hp })

    self.core = {
      entity = core_entity,
      health = core_health,
    }

    local half_x = dimensions.x / 2
    local half_z = dimensions.z / 2
    local cx = core_position.x
    local cz = core_position.z

    function self:level_bounds()
      return {
        min = { x = cx - half_x, z = cz - half_z },
        max = { x = cx + half_x, z = cz + half_z },
        center = { x = cx, z = cz },
      }
    end

    function self:start_game()
      self.mode:set("Playing")
    end

    -- isPlaying memo：上游 s.Memo(s => s.D(mode) == GameMode.Playing)
    local is_playing = s:call(Memo.new(function(ss)
      return ss:d(self.mode) == "Playing"
    end))

    -- 仅在 Playing 阶段挂载：重置金钱并监听 Core 死亡
    s:call(Phase.new(is_playing, function(ss)
      self.money:set(start_money)

      -- coreLost memo：上游用 core.IsEnabled，本端口映射为 health.is_alive
      local core_lost = ss:memo(function(sss)
        return not sss:d(self.core.health.is_alive)
      end)

      ss:phase(core_lost, function()
        self.mode:set("GameOver")
      end)
    end))
  end,
})

return GameState
