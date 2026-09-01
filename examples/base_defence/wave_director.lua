-- 05_BaseDefence 波次导演器（WaveDirector）。
--
-- 职责：在 game_state.mode == "Playing" 时驱动“平静→来袭→清场”循环。
-- 单波切片实现：固定 enemy_count、spawn_interval，不实现随波数升级的
-- tier/budget 系统（后续 ticket）。表现层替换：敌人死亡后由表现层自行处理，
-- 导演器只通过 health.is_alive 追踪存活数。
--
-- 注入的 spawn_enemy(front, position) 必须返回一个 handle，handle 需暴露：
--   handle.health.is_alive —— 可读信号（具备 :now()），true 表示仍存活。
-- 导演器内部会为每个 handle 挂载一个 tracker effect，在 is_alive 首次变为 false
-- 时减少剩余存活计数并自动卸载该 tracker。
--
-- 本组件只保留状态机壳（wave 状态、wave_started/wave_defeated 触发器与按
-- mode 路由的 root effect）；平静/来袭 phase 内的行为见
-- examples.base_defence.wave_cycle。

local Epoch = require("src.spoke.runtime.epoch")
local State = require("src.spoke.reactive.state")
local Trigger = require("src.spoke.reactive.trigger")
local Effect = require("src.spoke.reactive.effect")

local WaveCycle = require("examples.base_defence.wave_cycle")

local WaveDirector = Epoch.extend("WaveDirector", {
  constructor = function(self, config)
    config = config or {}
    self._config = config
    self.wave = State.new("wave", {
      number = 1,
      front = "None",
      starts_in = math.ceil(config.lull_duration or 8),
    })
    self.wave_started = Trigger.new("wave_started")
    self.wave_defeated = Trigger.new("wave_defeated")
  end,

  init = function(self, s)
    local config = self._config
    local game_state = config.game_state

    s:call(Effect.new("WaveDirectorRoot", function(s2)
      local is_playing = s2:memo(function(s3)
        return s3:d(game_state.mode) == "Playing"
      end)

      s2:phase(is_playing, function(s3)
        local is_assaulting = s3:memo(function(s4)
          return s4:d(self.wave).starts_in == 0
        end)
        local is_lull = s3:memo(function(s4)
          return not s4:d(is_assaulting)
        end)

        s3:phase(is_lull, function(s4)
          WaveCycle.lull(self, s4)
        end)
        s3:phase(is_assaulting, function(s4)
          WaveCycle.assault(self, s4)
        end)
      end)
    end))
  end,
})

return WaveDirector
