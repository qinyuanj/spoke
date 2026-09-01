-- 05_BaseDefence 侧边栏（SideBar）。
--
-- 职责：把 GameState.Mode 路由到四个面板（Pregame/Gameplay/GameOver/Victory），
-- Gameplay 面板内维护金钱、波次、剩余资源与悬停/放置消息的反应式文本。
-- 对应上游 Examples/05_BaseDefence/Scripts/UI/SideBar.cs 的面板路由与文本部分；
-- BuildItem 按钮/hotkey 的交互已由 BoardInteractions 的鼠标放置流取代，不在
-- 本模块重复实现。
--
-- 宿主等价物：面板路由用 EUI 节点的 set_visible 表达；文本为纯文本
-- （上游 uGUI rich text 标签在 headless mock 中不保留）。

local spoke = require("src.spoke")
local Epoch = spoke.Epoch
local Effect = spoke.Effect

local function is_signal(value)
  return type(value) == "table"
    and type(value.now) == "function"
    and type(value.subscribe) == "function"
end

local SideBar = Epoch.extend("SideBar", {
  constructor = function(self, config)
    config = config or {}
    self.host = config.host or require("examples.base_defence.host_mock")
    self.game_state = config.game_state or error("SideBar requires game_state", 2)
    self.wave_director = config.wave_director or error("SideBar requires wave_director", 2)
    self.interactions = config.interactions

    self.panels = nil
    self.texts = nil
  end,

  init = function(self, s)
    local host = self.host
    local game_state = self.game_state
    local wave_director = self.wave_director
    local interactions = self.interactions

    local owned = {}

    local function make(path, visible)
      local node = host.eui.node(path)
      node:set_visible(visible == true)
      owned[#owned + 1] = node
      return node
    end

    -- 上游 Setup()：四个面板初始全部隐藏；路由 effect 只点亮当前模式。
    local pregame = make("sidebar/pregame")
    local gameplay = make("sidebar/gameplay")
    local gameover = make("sidebar/gameover")
    local victory = make("sidebar/victory")

    local money_node = make("sidebar/gameplay/money")
    local wave_node = make("sidebar/gameplay/wave")
    local resources_node = make("sidebar/gameplay/resources")
    local message_node = make("sidebar/gameplay/message")
    message_node:set_text("")

    self.panels = {
      pregame = pregame,
      gameplay = gameplay,
      gameover = gameover,
      victory = victory,
    }
    self.texts = {
      money = money_node,
      wave = wave_node,
      resources = resources_node,
      message = message_node,
    }

    local function mount_panel(panel, sb)
      panel:set_visible(true)
      sb:on_cleanup(function()
        panel:set_visible(false)
      end)
    end

    -- 面板路由：与上游 s.Effect(panel) 同构——effect body 每次按 mode
    -- 选择挂载一个 panel effect；旧 panel effect 清理时把根节点隐藏。
    s:call(Effect.new("SideBar.Route", function(sb)
      local mode = sb:d(game_state.mode)

      if mode == "Pregame" then
        sb:effect("SideBar.Pregame", function(s2)
          mount_panel(pregame, s2)
        end)
      elseif mode == "Playing" then
        sb:effect("SideBar.Gameplay", function(s2)
          mount_panel(gameplay, s2)

          -- headless 下 EUI 节点没有父子层级；把 gameplay 子节点一起点亮，
          -- 这样面板路由在扁平 host-mock 里也可断言。
          money_node:set_visible(true)
          wave_node:set_visible(true)
          resources_node:set_visible(true)
          message_node:set_visible(true)
          s2:on_cleanup(function()
            money_node:set_visible(false)
            wave_node:set_visible(false)
            resources_node:set_visible(false)
            message_node:set_visible(false)
          end)

          s2:effect("SideBar.money", function(s3)
            local money = s3:d(game_state.money)
            local rate = s3:d(game_state.collect_rate)
            local wave = s3:d(wave_director.wave)
            local text = ("Money: $%.0f (+%.0f/s)"):format(money, rate)
            if wave and wave.starts_in == 0 then
              text = text .. "\nharvesting paused"
            end
            money_node:set_text(text)
          end)

          s2:effect("SideBar.wave", function(s3)
            local wave = s3:d(wave_director.wave)
            local header = ("Wave %d"):format(wave.number)
            local text
            if wave.starts_in == 0 then
              text = ("%s: %s attacking"):format(header, wave.front)
            elseif wave.front ~= "None" then
              text = ("%s: %s in %ds"):format(header, wave.front, wave.starts_in)
            else
              text = ("%s: in %ds"):format(header, wave.starts_in)
            end
            wave_node:set_text(text)
          end)

          if is_signal(game_state.resources_remaining) then
            s2:effect("SideBar.resources", function(s3)
              resources_node:set_text(("Resource Sites: %d"):format(s3:d(game_state.resources_remaining)))
            end)
          else
            resources_node:set_text("Resource Sites: 0")
          end

          if interactions and is_signal(interactions.placing) and is_signal(interactions.hovering) then
            s2:effect("SideBar.message", function(s3)
              local placing = s3:d(interactions.placing)
              local hovered = s3:d(interactions.hovering)
              if placing ~= nil then
                local label = placing.display_name or placing.key or "Building"
                message_node:set_text(("Placing %s — press Escape to cancel"):format(label))
              elseif hovered ~= nil and is_signal(hovered.hover_info) then
                local info = s3:d(hovered.hover_info)
                message_node:set_text(info and info.description or "")
              else
                message_node:set_text("")
              end
            end)
          end
        end)
      elseif mode == "GameOver" then
        sb:effect("SideBar.GameOver", function(s2)
          mount_panel(gameover, s2)
        end)
      else
        sb:effect("SideBar.Victory", function(s2)
          mount_panel(victory, s2)
        end)
      end
    end, game_state.mode))

    s:on_cleanup(function()
      for _, node in ipairs(owned) do
        if host.eui.nodes[node.path] == node then
          host.eui.destroy(node)
        end
      end
      self.panels = nil
      self.texts = nil
    end)
  end,
})

return SideBar
