local Epoch = require("common.packages.spoke.runtime.epoch")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local DockSlots = require("common.packages.spoke.runtime.dock_slots")

---@generic T
---@param value T
---@return T
local function identity(value)
  return value
end

---@param key any
local function assert_key(key)
  if type(key) ~= "string" or key == "" then
    error("Dock keys must be non-empty strings", 3)
  end
end

---@param epoch any
local function assert_unattached_epoch(epoch)
  if type(epoch) ~= "table" or type(epoch._attach) ~= "function" then
    error("Dock:call expects an Epoch", 3)
  end
  if epoch._attached then
    error("Dock:call expects an unattached Epoch", 3)
  end
end

---@class Spoke.Dock: Spoke.Epoch
---@field _child_slots Spoke.DockSlot[]
---@field _slot_by_key table<string, integer>
---@field _live_count integer
---@field _is_detaching boolean
---@field new fun(name?: string): Spoke.Dock
---@field _install fun(self: Spoke.Dock, key: string, epoch: Spoke.Epoch): Spoke.Epoch
---@field call fun(self: Spoke.Dock, key: string, epoch: Spoke.Epoch): Spoke.Epoch
---@field effect fun(self: Spoke.Dock, key: string, name_or_block: string | (fun(s: Spoke.EffectBuilder): any), ...: any): Spoke.Effect<any>
---@field drop fun(self: Spoke.Dock, key?: string)
---@field _compact fun(self: Spoke.Dock, reindex_all: boolean)
local Dock = Epoch.extend("Dock", {
  ---@param self Spoke.Dock
  constructor = function(self)
    DockSlots.reset(self)
    self._is_detaching = false
  end,

  ---@param self Spoke.Dock
  ---@param s Spoke.EpochBuilder
  ---@return nil
  init = function(self, s)
    s:on_cleanup(function()
      self._is_detaching = true
      DockSlots.detach_all(self)
    end)
    return nil
  end,

  ---@param self Spoke.Dock
  ---@param key string
  ---@param epoch Spoke.Epoch
  ---@return Spoke.Epoch
  _install = function(self, key, epoch)
    self:drop(key)
    if DockSlots.should_compact(self) then
      DockSlots.compact(self, false)
    end
    local index = DockSlots.append(self, key, epoch)
    local child_ticker = self._is_ticker and self or self._ticker
    ---@cast child_ticker Spoke.Ticker?
    epoch:_attach(self, index, child_ticker, nil, self._tree)
    return epoch
  end,

  ---@generic T: Spoke.Epoch
  ---@param self Spoke.Dock
  ---@param key string
  ---@param epoch T
  ---@return T
  call = function(self, key, epoch)
    if self._is_detaching then
      error("Cannot Call while detaching", 2)
    end
    assert_key(key)
    assert_unattached_epoch(epoch)

    SpokeRuntime.push({ type = "Dock", epoch = self, phase = "Dock" })
    local ok, result = xpcall(function()
      return self:_install(key, epoch)
    end, identity)
    SpokeRuntime.pop()

    if not ok then
      error(result, 0)
    end
    return result
  end,

  ---@param self Spoke.Dock
  ---@param a string
  ---@param b string | fun(s: Spoke.EffectBuilder): any
  ---@param ... any
  ---@return Spoke.Effect<any>
  effect = function(self, a, b, ...)
    assert_key(a)
    local Effect = require("common.packages.spoke.reactive.effect")
    local parse_effect_args = require("common.packages.spoke.reactive.computation")._parse_effect_args
    local name, block, triggers = parse_effect_args(b, ...)
    if name ~= nil then
      return self:call(a, Effect.new(name, block, triggers))
    end
    return self:call(a, Effect.new(block, triggers))
  end,

  ---@param self Spoke.Dock
  ---@param key? string
  drop = function(self, key)
    if key == nil then
      return
    end
    if type(key) ~= "string" then
      error("Dock keys must be non-empty strings", 2)
    end
    local child = DockSlots.find(self, key)
    if child == nil then
      return
    end

    DockSlots.release(self, key)

    local handle = child._frame_handle
    if handle and handle:is_alive() then
      handle:on_pop_self(function()
        child:detach()
      end)
    else
      child:detach()
    end
  end,

  ---@param self Spoke.Dock
  ---@param reindex_all boolean
  _compact = function(self, reindex_all)
    DockSlots.compact(self, reindex_all)
  end,

  ---@param self Spoke.Dock
  _refresh_coords = function(self)
    Epoch._refresh_coords(self)
    DockSlots.compact(self, true)
  end,

  ---@param self Spoke.Dock
  ---@param store? Spoke.Epoch[]
  ---@return Spoke.Epoch[]
  _get_children = function(self, store)
    return DockSlots.children(self, store)
  end,
})

return Dock
