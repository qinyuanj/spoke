-- 05_BaseDefence 棋盘交互（悬停 + 放置）。
--
-- 职责：根据鼠标位置发布悬停单位、判断放置有效性并响应点击完成购买/放置。
-- 对应上游 Examples/05_BaseDefence/Scripts/UI/BoardInteractions.cs。
--
-- #23 表现层：CoverageDisplay/LinkDisplay 按 placing/hovering 状态把覆盖圈与
-- 电力连线渲染为 EUI ring/line 节点（host-mock 下只保留可断言状态）。
--
-- 关于 phase body 重跑：本端口 Phase 在 mount_when 为 true 期间，其 block 内
-- s:d 读取的信号变化时会重跑 body 并清理旧附件，与上游 BoardInteractions 靠
-- 此在 placing 变化时切换 FindHovered / PlaceBuilding 的行为一致。
--
-- 实现说明：
--   碰撞传感器在 init 层创建，确保 Manual 树在 game_tick:tick() 不自动 flush 时，
--   传感器仍能在首次 zone:tick() 就参与计算；hovering/placement_valid/点击响应
--   放在 Phase(is_playing) 内，只在 Playing 且鼠标在 bounds 内时生效。

local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local State = spoke.State
local Effect = spoke.Effect
local Phase = require("src.spoke.reactive.phase")
local Memo = require("src.spoke.reactive.memo")

local CoverageDisplay = require("examples.base_defence.coverage_display")
local LinkDisplay = require("examples.base_defence.link_display")

local host_default = require("examples.base_defence.host_mock")

-- 调色板对齐上游 BoardInteractions.cs 的序列化默认值。
local POWER_COVERAGE_COLOUR = { r = 1, g = 0.7372549, b = 0, a = 1 }
local RADAR_COVERAGE_COLOUR = { r = 1, g = 0.7372549, b = 0, a = 1 }
local TURRET_COVERAGE_COLOUR = { r = 1, g = 0.7372549, b = 0, a = 1 }
local REPAIR_COVERAGE_COLOUR = { r = 1, g = 0.7372549, b = 0, a = 1 }
local POWER_LINK_COLOUR = { r = 0, g = 1, b = 1, a = 1 }
local UNIT_RING_COLOUR = { r = 0, g = 1, b = 1, a = 1 }
local VALID_PLACEMENT_COLOUR = { r = 0, g = 1, b = 0, a = 1 }
local INVALID_PLACEMENT_COLOUR = { r = 1, g = 0, b = 0, a = 1 }

local BoardInteractions = Epoch.extend("BoardInteractions", {
  constructor = function(self, config)
    config = config or {}
    self.host = config.host or host_default
    self.game_state = config.game_state or error("BoardInteractions requires game_state", 2)
    self.input_signals = config.input_signals or error("BoardInteractions requires input_signals", 2)
    self.pool = config.pool or error("BoardInteractions requires pool", 2)

    if not self.game_state.ground_zone then
      error("BoardInteractions requires game_state.ground_zone", 2)
    end
    if not self.game_state.power_zone then
      error("BoardInteractions requires game_state.power_zone", 2)
    end

    self.placing = State.new("BoardInteractions.placing", nil)
    self.hovering = State.new("BoardInteractions.hovering", nil)
    self.hovering_circle = State.new("BoardInteractions.hovering_circle", nil)
    self.placement_valid = State.new("BoardInteractions.placement_valid", false)
  end,

  init = function(self, s)
    local host = self.host
    local game_state = self.game_state
    local input_signals = self.input_signals
    local view = input_signals.view
    local placing = self.placing
    local hovering = self.hovering
    local hovering_circle = self.hovering_circle
    local placement_valid = self.placement_valid

    -- 传感器在 init 层创建，随宿主输入移动；这样无论树是否 auto-flush，
    -- zone:tick() 都能采样到最新鼠标位置。
    local hover_circle = { center = { x = 0, y = 0, z = 0 }, radius = 0 }
    local footprint_circle = { center = { x = 0, y = 0, z = 0 }, radius = 0 }
    local power_circle = { center = { x = 0, y = 0, z = 0 }, radius = 0 }

    local function sample_mouse_to(circle, radius)
      local p = host.input.get_mouse_world_point()
      if p then
        circle.center.x = p.x
        circle.center.z = p.z
      end
      circle.radius = radius
      return circle
    end

    local hover_sensor = s:use(game_state.ground_zone:add_sensor(function()
      return sample_mouse_to(hover_circle, 0)
    end))

    local footprint_sensor = s:use(game_state.ground_zone:add_sensor(function()
      local item = placing:now()
      local radius = item and item.radius or 0
      return sample_mouse_to(footprint_circle, radius)
    end))

    local power_sensor = s:use(game_state.power_zone:add_sensor(function()
      return sample_mouse_to(power_circle, 0)
    end, function(owner)
      return owner.is_provider == true
    end))

    local is_playing = s:call(Memo.new("BoardInteractions.is_playing", function(ss)
      return ss:d(game_state.mode) == "Playing"
    end, game_state.mode))

    local has_mouse_point = s:call(Memo.new("BoardInteractions.has_mouse_point", function(ss)
      local p = ss:d(view.mouse_point)
      if p == nil then
        return false
      end
      local b = game_state:level_bounds()
      return p.x >= b.min.x and p.x <= b.max.x
          and p.z >= b.min.z and p.z <= b.max.z
    end, view.mouse_point))

    -- 放置有效性：只在 Playing、有鼠标点、有放置项时计算。
    local is_valid = s:call(Memo.new("BoardInteractions.is_valid", function(ss)
      if not ss:d(is_playing) or not ss:d(has_mouse_point) then
        return false
      end
      local item = ss:d(placing)
      if item == nil then
        return false
      end
      local ground_overlaps = ss:d(footprint_sensor.overlaps)
      local power_overlaps = ss:d(power_sensor.overlaps)
      return #ground_overlaps == 0 and #power_overlaps > 0
    end, is_playing, has_mouse_point, placing, footprint_sensor.overlaps, power_sensor.overlaps))

    s:call(Effect.new("BoardInteractions.sync_validity", function(ss)
      placement_valid:set(ss:d(is_valid))
    end, is_valid))

    s:call(Effect.new("BoardInteractions.sync_hovering", function(ss)
      if not ss:d(is_playing) or not ss:d(has_mouse_point) or ss:d(placing) ~= nil then
        hovering:set(nil)
        return
      end
      local overlaps = ss:d(hover_sensor.overlaps)
      local hit = overlaps[1]
      if hit and hit.owner and hit.owner.hover_info then
        hovering:set(hit.owner)
        hovering_circle:set({
          center = {
            x = hit.circle.center.x,
            y = hit.circle.center.y,
            z = hit.circle.center.z,
          },
          radius = hit.circle.radius,
        })
      else
        hovering:set(nil)
        hovering_circle:set(nil)
      end
    end, is_playing, has_mouse_point, placing, hover_sensor.overlaps))

    s:call(Phase.new("BoardInteractions.playing", is_playing, function(ss)
      -- 离开 Playing 时取消当前放置；hovering/placement_valid 由上面的 effect 清。
      ss:on_cleanup(function()
        placing:set(nil)
      end)

      ss:subscribe(input_signals.left_click, function()
        if not is_valid:now() then
          return
        end
        local p = view.mouse_point:now()
        if p == nil then
          return
        end
        local item = placing:now()
        if item == nil then
          return
        end
        self.pool:spawn(item, { x = p.x, y = 0, z = p.z })
        game_state.money:update(function(m)
          return m - item.cost
        end)
        placing:set(nil)
      end)

      ss:subscribe(input_signals.right_click, function()
        placing:set(nil)
      end)

      -- ═══ #23 表现层：覆盖圈 / 电力连线 → EUI ring/line ═══
      local bounds = game_state:level_bounds()
      local half_x = (bounds.max.x - bounds.min.x) / 2
      local half_z = (bounds.max.z - bounds.min.z) / 2
      local board_area = {
        center = { x = bounds.center.x, y = 0, z = bounds.center.z },
        radius = math.sqrt(half_x * half_x + half_z * half_z),
      }
      local function board_area_fn()
        return board_area
      end

      local function zone_for(coverage)
        if coverage == "Power" then
          return game_state.power_zone, function(owner)
            return owner.is_provider == true
          end
        elseif coverage == "Radar" then
          return game_state.radar_zone, nil
        elseif coverage == "Turret" then
          return game_state.turret_zone, nil
        elseif coverage == "Repair" then
          return game_state.repair_zone, nil
        end
        return nil, nil
      end

      local function coverage_colour(coverage)
        if coverage == "Radar" then return RADAR_COVERAGE_COLOUR end
        if coverage == "Turret" then return TURRET_COVERAGE_COLOUR end
        if coverage == "Repair" then return REPAIR_COVERAGE_COLOUR end
        return POWER_COVERAGE_COLOUR
      end

      -- 无悬停且无放置：显示电网完整生成树。
      ss:effect("BoardInteractions.idle_links", function(s3)
        if s3:d(hovering) ~= nil or s3:d(placing) ~= nil then
          return
        end
        LinkDisplay.draw_all(s3, {
          host = host,
          path = "board/power_links",
          colour = POWER_LINK_COLOUR,
        })
      end, hovering, placing)

      -- 悬停：覆盖圈 + 该单位 parent 链 + 单位高亮环。
      ss:effect("BoardInteractions.show_hovered", function(s3)
        local hovered = s3:d(hovering)
        if hovered == nil then
          return
        end

        local info = s3:d(hovered.hover_info)
        local zone, filter = zone_for(info.coverage)
        if zone then
          s3:effect("BoardInteractions.hover_coverage", function(s4)
            CoverageDisplay.draw_zone(s4, {
              host = host,
              zone = zone,
              path = "board/hover_coverage",
              area = board_area_fn,
              filter = filter,
              colour = coverage_colour(info.coverage),
            })
          end)
        end

        if info.power_node then
          s3:effect("BoardInteractions.hover_link", function(s4)
            LinkDisplay.draw_chain(s4, {
              host = host,
              path = "board/hover_link",
              start = info.power_node,
              colour = POWER_LINK_COLOUR,
            })
          end)
        end

        local circle = s3:d(hovering_circle)
        if circle then
          -- 上游高亮环 = footprint 半径 × 1.5（BoardInteractions.ShowHovered）。
          local ring = {
            center = circle.center,
            radius = circle.radius * 1.5,
          }
          s3:effect("BoardInteractions.hover_ring", function(s4)
            CoverageDisplay.draw_circle(s4, {
              host = host,
              path = "board/hover_ring",
              circle = ring,
              colour = UNIT_RING_COLOUR,
            })
          end)
        end
      end, hovering, hovering_circle)

      -- 放置：电力覆盖 + 放置类型覆盖 + 随鼠标移动的 footprint。
      ss:effect("BoardInteractions.placement_display", function(s3)
        local item = s3:d(placing)
        if item == nil then
          return
        end

        s3:effect("BoardInteractions.placement_power", function(s4)
          CoverageDisplay.draw_zone(s4, {
            host = host,
            zone = game_state.power_zone,
            path = "board/placement_power",
            area = board_area_fn,
            filter = function(owner)
              return owner.is_provider == true
            end,
            colour = POWER_COVERAGE_COLOUR,
          })
        end)

        if item.coverage and item.coverage ~= "Power" then
          local zone, filter = zone_for(item.coverage)
          if zone then
            s3:effect("BoardInteractions.placement_coverage", function(s4)
              CoverageDisplay.draw_zone(s4, {
                host = host,
                zone = zone,
                path = "board/placement_coverage",
                area = board_area_fn,
                filter = filter,
                colour = coverage_colour(item.coverage),
              })
            end)
          end
        end

        local footprint = s3:memo(function(m)
          local p = m:d(view.mouse_point)
          if p == nil then
            return nil
          end
          return {
            center = { x = p.x, y = 0, z = p.z },
            radius = item.radius or 0.6,
          }
        end)
        local footprint_colour = s3:memo(function(m)
          if m:d(placement_valid) then
            return VALID_PLACEMENT_COLOUR
          end
          return INVALID_PLACEMENT_COLOUR
        end)

        s3:effect("BoardInteractions.placement_footprint", function(s4)
          CoverageDisplay.draw_circle(s4, {
            host = host,
            path = "board/placement_footprint",
            circle = footprint,
            colour = footprint_colour,
          })
        end)
      end, placing)
    end))
  end,
})

return BoardInteractions
