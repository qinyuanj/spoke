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
-- 与上游的偏差：上游每波 Random.Range(1,5) 随机进攻方向；本实现默认按波次
-- 做确定性伪随机（未注入 pick_front 时），保证同一局可复现且不会永远从南面
-- 进攻。lull 结束发布的 front 对齐上游 wave.Now.Front 语义（lull 短于
-- front_reveal_time 时保持 "None"）。

local Epoch = require("src.spoke.runtime.epoch")
local State = require("src.spoke.reactive.state")
local Trigger = require("src.spoke.reactive.trigger")
local Effect = require("src.spoke.reactive.effect")

local FRONTS = { "West", "East", "South", "North" }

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
          self:_lull(s4)
        end)
        s3:phase(is_assaulting, function(s4)
          self:_assault(s4)
        end)
      end)
    end))
  end,
})

local function default_pick_front(wave_number)
  -- 确定性伪随机：以波次为种子（上游每波 Random.Range(1,5)）。
  local seed = (wave_number * 2654435761) % 2147483648
  seed = (seed * 1103515245 + 12345) % 2147483648
  return FRONTS[1 + (seed % #FRONTS)]
end

function WaveDirector:_lull(s)
  local config = self._config
  local chosen = config.pick_front
      and config.pick_front()
    or default_pick_front(self.wave:now().number)
  if not self:_is_valid_front(chosen) then
    chosen = "South"
  end

  s:coroutine(config.game_tick, function(yield)
    local remaining = config.lull_duration
    local last_time = config.game_tick:time()
    while remaining > 0 do
      local front = remaining <= config.front_reveal_time and chosen or "None"
      self.wave:set({
        number = self.wave:now().number,
        front = front,
        starts_in = math.ceil(remaining),
      })
      yield()
      local now = config.game_tick:time()
      remaining = remaining - (now - last_time)
      last_time = now
    end
    -- 对齐上游 wave.Now.Front：lull 短于 front_reveal_time 时保持 "None"。
    self.wave:set({
      number = self.wave:now().number,
      front = self.wave:now().front,
      starts_in = 0,
    })
    self.wave_started:invoke(self.wave:now())
  end)
end

function WaveDirector:_assault(s)
  local config = self._config
  local done_spawning = State.new(false)
  local remaining = State.new(0)
  local dock = s:dock()
  local spawn_serial = 0

  s:coroutine(config.game_tick, function(yield, wait_seconds)
    yield()
    for _ = 1, config.enemy_count do
      local front = self.wave:now().front
      local position = self:_edge_point(front)
      local handle = config.spawn_enemy(front, position)
      remaining:update(function(x) return x + 1 end)

      spawn_serial = spawn_serial + 1
      local key = "enemy_tracker_" .. spawn_serial
      local counted = false
      dock:call(key, Effect.new("EnemyTracker", function(s2)
        if s2:d(handle.health.is_alive) then
          return
        end
        if not counted then
          counted = true
          remaining:update(function(x) return x - 1 end)
          dock:drop(key)
        end
      end))

      wait_seconds(config.spawn_interval)
    end
    done_spawning:set(true)
  end)

  s:effect(function(s2)
    if s2:d(done_spawning) and s2:d(remaining) == 0 then
      local defeated = self.wave:now()
      self.wave:set({
        number = defeated.number + 1,
        front = "None",
        starts_in = math.ceil(config.lull_duration),
      })
      self.wave_defeated:invoke(defeated)
    end
  end)
end

function WaveDirector:_is_valid_front(front)
  for _, f in ipairs(FRONTS) do
    if f == front then
      return true
    end
  end
  return false
end

function WaveDirector:_edge_point(front)
  local bounds = self._config.game_state:level_bounds()
  local margin = self._config.spawn_margin
  local min_x, max_x = bounds.min.x, bounds.max.x
  local min_z, max_z = bounds.min.z, bounds.max.z
  local x = min_x + math.random() * (max_x - min_x)
  local z = min_z + math.random() * (max_z - min_z)

  if front == "West" then
    return { x = min_x - margin, y = 0, z = z }
  elseif front == "East" then
    return { x = max_x + margin, y = 0, z = z }
  elseif front == "South" then
    return { x = x, y = 0, z = min_z - margin }
  else
    return { x = x, y = 0, z = max_z + margin }
  end
end

return WaveDirector
