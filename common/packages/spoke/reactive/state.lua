local Trigger = require("common.packages.spoke.reactive.trigger")

---@class Spoke.State<T>: Spoke.Signal<T>
---@field name string?
---@field private _value T
---@field private _trigger Spoke.Trigger<T>
---@field private _equals fun(a: T, b: T): boolean
local State = {}
State.__index = State

---@param a any
---@param b any
---@return boolean
local function default_equals(a, b)
  return a == b
end

---@generic T
---@overload fun(): Spoke.State<any>
---@overload fun(initial: T): Spoke.State<T>
---@overload fun(initial: T, equals: fun(a: T, b: T): boolean): Spoke.State<T>
---@overload fun(name: string, initial: T, equals?: fun(a: T, b: T): boolean): Spoke.State<T>
---@param ... any
---@return Spoke.State<any>
function State.new(...)
  local arg_count = select("#", ...)
  local args = { ... }
  local name = nil
  local initial = nil
  local equals = nil

  if arg_count == 0 then
    initial = nil
  elseif arg_count == 1 then
    initial = args[1]
  elseif arg_count >= 2 then
    if type(args[1]) == "string" then
      name = args[1]
      initial = args[2]
      equals = args[3]
    else
      initial = args[1]
      equals = args[2]
    end
  end

  local self = setmetatable({
    name = name,
    _value = initial,
    _trigger = Trigger.new(),
    _equals = equals or default_equals,
  }, State)
  return self
end

---@return any
function State:now()
  return self._value
end

---@param value any
function State:set(value)
  if self._equals(self._value, value) then
    return
  end
  self._value = value
  self._trigger:invoke(value)
end

---@param fn? fun(current: any): any
function State:update(fn)
  if fn == nil then
    return
  end
  self:set(fn(self._value))
end

---@param fn fun(value: any)
---@return Spoke.SpokeHandle
function State:subscribe(fn)
  return self._trigger:subscribe(fn)
end

---@param fn fun(value: any)
function State:unsubscribe(fn)
  self._trigger:unsubscribe(fn)
end

return State
