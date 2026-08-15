-- 05_BaseDefence 垂直切片组合根。
--
-- 职责：把 GameState、WaveDirector、StatusUI 挂载到同一棵 SpokeTree 下，并
-- 注入 spawn_enemy 把每个 Enemy 挂进树里。胜利接线也在这里：wave_defeated
-- 时若仍处于 Playing，则把模式设为 Victory（本切片简化，上游 #20 后续 ticket
-- 才实现资源采尽胜利）。
--
-- 集成范式：Auto-first（ADR 0004）。本文件只提供组合根 Epoch；宿主/测试按
-- 需要选择 SpokeTree.spawn（Auto）或 spawn_manual（Manual）。生产环境用 Auto：
-- 宿主事件回调里改状态 → SpokeRuntime 同步排空 → 渲染在回调返回前完成。
-- 无头测试使用 Manual 树 + game_tick:advance(...) 进行确定性步进。

local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local Effect = spoke.Effect
local Dock = spoke.Dock

local GameState = require("examples.base_defence.game_state")
local WaveDirector = require("examples.base_defence.wave_director")
local StatusUI = require("examples.base_defence.status_ui")
local SideBar = require("examples.base_defence.sidebar")
local Announcer = require("examples.base_defence.announcer")

-- 确保 s:coroutine 扩展已加载（WaveDirector 与 Enemy 都依赖它）。
require("examples.base_defence.coroutine")

-- Enemy 采用惰性 require，避免在加载本组合根时污染 package.loaded。
-- 本组合根属于真实切片，因此加载 Enemy 前重置 Health/Enemy 缓存，确保使用
-- 真实 Health 实现（部分组件测试会注入 Health stub，不影响此处）。
local Enemy
local function get_enemy_class()
  if not Enemy then
    package.loaded["examples.base_defence.health"] = nil
    package.loaded["examples.base_defence.enemy"] = nil
    Enemy = require("examples.base_defence.enemy")
  end
  return Enemy
end

local host_default = require("examples.base_defence.host_mock")

local GameRoot = Epoch.extend("GameRoot", {
  constructor = function(self, config)
    config = config or {}
    self.host = config.host or host_default
    self.game_tick = config.game_tick or error("GameRoot requires game_tick", 2)

    self.game_state_config = config.game_state or {}
    self.game_state_config.host = self.game_state_config.host or self.host

    self.wave_director_config = config.wave_director or {}
    self.enemy_config = config.enemy or {}

    self.game_state = nil
    self.wave_director = nil
    self.status_ui = nil
    self.side_bar = nil
    self.announcer = nil
    self.enemies = {}
  end,

  init = function(self, s)
    -- effect/memo/phase/dock/subscribe 等组合原语只在 EffectBuilder 上，
    -- 所以用一个不读信号的 Effect 子 epoch 当组合作用域。
    s:call(Effect.new("GameRoot.Composition", function(ss)
      local game_state = ss:call(GameState.new(self.game_state_config))
      self.game_state = game_state

      -- 上游每个 wave 用一个 Dock 持有该波敌人；本切片按波创建 Dock。
      -- Enemy 死亡时会自行销毁宿主实体（Enemy.Dead Phase），组合根在波次
      -- 清场后把整个 wave Dock 卸下，避免单个死亡即 detach 时与测试 stub
      -- 的 cleanup 行为产生竞态。
      local waves_dock = ss:dock("waves")
      local current_wave_dock
      local enemy_serial = 0

      local function spawn_enemy(front, position)
        enemy_serial = enemy_serial + 1
        local key = "enemy_" .. enemy_serial
        local enemy = get_enemy_class().new({
          host = self.host,
          game_tick = self.game_tick,
          game_state = game_state,
          position = position,
          max_hp = self.enemy_config.max_hp,
          move_speed = self.enemy_config.move_speed,
          stop_distance = self.enemy_config.stop_distance,
          fire_rate = self.enemy_config.fire_rate,
          damage = self.enemy_config.damage,
        })

        if not current_wave_dock then
          error("spawn_enemy called before any wave_started", 2)
        end
        current_wave_dock:call(key, enemy)

        self.enemies[#self.enemies + 1] = enemy
        return enemy
      end

      local wave_director = ss:call(WaveDirector.new({
        game_state = game_state,
        game_tick = self.game_tick,
        spawn_enemy = spawn_enemy,
        lull_duration = self.wave_director_config.lull_duration,
        front_reveal_time = self.wave_director_config.front_reveal_time,
        spawn_interval = self.wave_director_config.spawn_interval,
        enemy_count = self.wave_director_config.enemy_count,
        spawn_margin = self.wave_director_config.spawn_margin,
        pick_front = self.wave_director_config.pick_front,
      }))
      self.wave_director = wave_director

      -- 最简文本 HUD（#20 切片遗留）与完整 SideBar/Announcer（#23）并存：
      -- 前者保持旧 e2e 的 hud/* 路径稳定，后者补齐四面板路由与事件播报。
      self.status_ui = ss:call(StatusUI.new({
        host = self.host,
        game_state = game_state,
        wave_director = wave_director,
      }))

      self.side_bar = ss:call(SideBar.new({
        host = self.host,
        game_state = game_state,
        wave_director = wave_director,
      }))

      self.announcer = ss:call(Announcer.new({
        host = self.host,
        game_state = game_state,
        wave_director = wave_director,
        game_tick = self.game_tick,
      }))

      -- 每波开始时新建一个 Dock 盛放该波敌人。
      ss:subscribe(wave_director.wave_started, function(w)
        current_wave_dock = Dock.new("wave_" .. w.number)
        waves_dock:call("wave_" .. w.number, current_wave_dock)
      end)

      -- 胜利接线：wave_defeated 且仍处于 Playing 时进入 Victory；同时卸下
      -- 本波敌人 Dock。
      ss:subscribe(wave_director.wave_defeated, function(w)
        waves_dock:drop("wave_" .. w.number)
        current_wave_dock = nil
        if game_state.mode:now() == "Playing" then
          game_state.mode:set("Victory")
        end
      end)
    end))
  end,
})

return GameRoot
