-- 05_BaseDefence 主基地组件（Core）。
--
-- 职责：作为电网根节点与游戏失败条件，组合一个 Building 兄弟组件负责生命值、
-- footprint 与受击反馈。
-- 对应上游 Examples/05_BaseDefence/Scripts/Units/Buildings/Core.cs。
--
-- 既定裁剪（ADR）：
--   - 命中闪烁 → 实体变色（由 Building 统一实现）；
--   - 碎裂/爆炸特效裁掉，死亡时 print 消息并回收/销毁实体；
--   - 真实 PowerNode 的范围供电逻辑留在 ticket #22，本文件把 Core 当作电网根，
--     通过 provide_range 在 power_zone 注册 provider collider 作为后续接线的占位。
--
-- 建筑实体由外部注入（pool 或组合方拥有生命周期），本组件不自行 spawn 实体。

local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local State = spoke.State
local Effect = spoke.Effect
local Phase = spoke.Phase
local Building = require("examples.base_defence.building")

local Core = Epoch.extend("Core", {
  constructor = function(self, config)
    config = config or {}
    self.host = config.host or require("examples.base_defence.host_mock")
    self.entity = config.entity or error("Core requires entity", 2)
    self.max_hp = config.max_hp or error("Core requires max_hp", 2)
    self.display_name = config.display_name or "Core"
    self.provide_range = config.provide_range or 4
    self.power_zone = config.power_zone
    self.ground_zone = config.ground_zone
    self.game_tick = config.game_tick
    self.pool = config.pool
    self.pool_instance = config.pool_instance
  end,

  init = function(self, s)
    local host = self.host
    local entity = self.entity
    local display_name = self.display_name
    local provide_range = self.provide_range
    local power_zone = self.power_zone

    -- Core 是电网根，恒有电；真实 PowerNode 见 ticket #22。
    local power_stub = { has_power = State.new(true) }

    -- 组合 Building 负责生命值、footprint、受击闪烁、死亡回收。
    -- footprint 的 owner 设为 Core，使 BoardInteractions 悬停时能返回 Core 实例。
    self.building = s:call(Building.new({
      host = host,
      entity = entity,
      max_hp = self.max_hp,
      display_name = display_name,
      ground_zone = self.ground_zone,
      ground_collider_owner = self,
      power = power_stub,
      game_tick = self.game_tick,
      pool = self.pool,
      pool_instance = self.pool_instance,
    }))

    -- 对外暴露组合根，敌人/game_state 靠 .entity / .health 找到 Core。
    self.health = self.building.health
    self.entity = entity

    -- 悬浮提示。
    self.hover_info = State.new({
      description = display_name:upper()
        .. "\n\nSeeds the power grid; all buildings must trace a path to it for power.\n\n"
        .. "Game is over if this building is destroyed.",
      coverage = "Power",
      power_node = self,
    })

    -- 存活期间在 power_zone 注册 provider collider。
    if power_zone then
      s:call(Phase.new("Core.power_provider", self.health.is_alive, function(s2)
        s2:use(power_zone:add_collider(
          { is_provider = true, node = self },
          function()
            return { center = entity:get_position(), radius = provide_range }
          end
        ))
      end))
    end

    -- 死亡消息（上游爆炸特效的裁剪对应物）。
    s:call(Effect.new("Core.death_message", function(s2)
      if not s2:d(self.health.is_alive) then
        print(display_name .. " destroyed")
      end
    end, self.health.is_alive))
  end,
})

return Core
