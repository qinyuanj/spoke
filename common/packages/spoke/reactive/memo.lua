local Computation = require("common.packages.spoke.reactive.computation")
local State = require("common.packages.spoke.reactive.state")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")

local MemoBuilder = EffectBuilder.MemoBuilder

local collect_triggers = Computation._collect_triggers

---@alias Spoke.MemoSelector<T> fun(s: Spoke.MemoBuilder): T

---@class Spoke.Memo<T>: Spoke.Computation, Spoke.Signal<T>
---@field _selector Spoke.MemoSelector<T>?
---@field _state Spoke.State<T>
---@field new fun(name_or_selector: string | Spoke.MemoSelector<any>?, ...: any): Spoke.Memo<any>
local Memo = Computation.extend("Memo", {
  ---@param self Spoke.Memo<any>
  ---@param selector? Spoke.MemoSelector<any>
  ---@param ... Spoke.TriggerList
  constructor = function(self, selector, ...)
    if selector ~= nil and type(selector) ~= "function" then
      error("Memo selector must be a function", 2)
    end
    local triggers = collect_triggers(...)
    Computation.constructor(self, triggers)
    self._selector = selector
    self._state = State.new()
  end,

  ---@param self Spoke.Memo<any>
  ---@param s Spoke.EpochBuilder
  on_run = function(self, s)
    if self._selector == nil then
      return
    end
    local builder = MemoBuilder.new(function(signal)
      self:_add_dynamic_trigger(signal)
    end, s)
    self._state:set(self._selector(builder))
  end,
})

---@return any
function Memo:now()
  return self._state:now()
end

---@param fn fun(value: any)
---@return Spoke.SpokeHandle
function Memo:subscribe(fn)
  return self._state:subscribe(fn)
end

---@param fn fun(value: any)
function Memo:unsubscribe(fn)
  return self._state:unsubscribe(fn)
end

return Memo
