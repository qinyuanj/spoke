local Epoch = require("src.spoke.runtime.epoch")
local Heap = require("src.spoke.runtime.heap")
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime")

local Ticker = {}
Ticker.__index = Ticker
Ticker.__tostring = Epoch.__tostring
Ticker._default_name = "Ticker"
Ticker.is_ticker = true
Ticker.auto_arm_tick_after_init = false
setmetatable(Ticker, { __index = Epoch })

local TickerBuilder = {}
TickerBuilder.__index = TickerBuilder

local TickerPorts = {}
TickerPorts.__index = TickerPorts

local TickContext = {}
TickContext.__index = TickContext

local function new_class(parent, name, definition)
  local class = {
    _default_name = name,
    __tostring = Epoch.__tostring,
  }
  class.__index = class
  setmetatable(class, { __index = parent })
  for key, value in pairs(definition or {}) do
    class[key] = value
  end
  function class.new(...)
    return Epoch._new_instance(class, ...)
  end
  return class
end

function Ticker.extend(name, definition)
  return new_class(Ticker, name, definition)
end

function Ticker.new(...)
  return Epoch._new_instance(Ticker, ...)
end

function Ticker:bootstrap()
  error("Ticker subclasses must implement bootstrap", 2)
end

function Ticker:init(builder)
  self._pending = Heap.new(function(a, b)
    return a:compare_to(b)
  end)
  self._on_tick = {}
  self._paused = false
  self._is_ticking = false
  self._in_on_tick = false
  self._bootstrap_active = true
  local ticker_builder = setmetatable({
    _builder = builder,
    _ticker = self,
  }, TickerBuilder)
  local ok, root = xpcall(function()
    return self:bootstrap(ticker_builder)
  end, function(error_value)
    return error_value
  end)
  self._bootstrap_active = false
  if not ok then
    error(root, 0)
  end
  if type(root) ~= "table" or type(root._attach) ~= "function" then
    error("Ticker bootstrap must return an unattached Epoch", 2)
  end
  builder:call(root)

  return function()
    if self._paused or not self:has_pending() then
      return
    end
    self._did_continue = false
    -- _is_ticking is set by Epoch:_tick for the whole tick frame (upstream
    -- isTicking), so rollback-phase schedules are absorbed by this pass;
    -- _in_on_tick guards tick_next()'s "must be inside on_tick" rule.
    self._in_on_tick = true
    local callbacks = self._on_tick
    local tick_ok, tick_error = xpcall(function()
      for _, callback in ipairs(callbacks) do
        if not self._paused then
          callback(setmetatable({ _ticker = self }, TickContext))
        end
      end
      if not self._did_continue and not self._paused then
        error("Ticker must tick_next() or pause() during on_tick")
      end
      if self:has_pending() and not self._paused then
        self:_request_upstream()
      end
    end, function(error_value)
      return error_value
    end)
    self._in_on_tick = false
    if not tick_ok then
      error(tick_error, 0)
    end
  end
end

function Ticker:_request_upstream()
  if self._is_manual then
    return
  end
  local request = function()
    if self._is_tree then
      SpokeRuntime.schedule(self)
    elseif self._request_tick then
      self._request_tick()
    end
  end
  local frame = self._frame_handle
  if frame and frame:is_alive() then
    frame:on_pop_self(request)
  else
    request()
  end
end

function Ticker:_schedule(epoch)
  if self.is_detached or self.fault or epoch.is_detached or epoch.fault then
    return
  end
  local had_pending = self:has_pending()
  self._pending:insert(epoch)
  if not self._is_ticking and not had_pending and not self._paused then
    self:_request_upstream()
  end
end

function Ticker:has_pending()
  if not self._pending then
    return false
  end
  while self._pending:count() > 0 do
    local epoch = self._pending:peek_min()
    if epoch.is_detached or epoch.fault then
      self._pending:remove_min()
    else
      return true
    end
  end
  return false
end

function Ticker:peek_next()
  if not self:has_pending() then
    return nil
  end
  return self._pending:peek_min()
end

function Ticker:tick_next()
  if not self._in_on_tick then
    error("tick_next() must be called from within an on_tick block", 2)
  end
  if not self:has_pending() then
    error("Ticker has no pending epochs", 2)
  end
  self._did_continue = true
  local epoch = self._pending:remove_min()
  epoch:_tick()
  return epoch
end

function Ticker:pause()
  if self._paused then
    return
  end
  self._paused = true
end

function Ticker:resume()
  if not self._paused then
    return
  end
  self._paused = false
  if self:has_pending() and not self._is_ticking then
    self:_request_upstream()
  end
end

function Ticker:_discard_pending()
  if not self._pending then
    return
  end
  while self._pending:count() > 0 do
    local epoch = self._pending:remove_min()
    epoch._is_pending = false
    if type(epoch._discard_pending) == "function" then
      epoch:_discard_pending()
    end
  end
end

function Ticker:_clear_pending()
  self:_discard_pending()
end

function TickerBuilder:_assert_bootstrap()
  local frame = self._ticker._frame_handle
  if not self._ticker._bootstrap_active
    or not frame
    or not frame:is_top() then
    error("Cannot mutate a Ticker outside its bootstrap block", 3)
  end
end

function TickerBuilder:on_tick(fn)
  self:_assert_bootstrap()
  if type(fn) ~= "function" then
    error("TickerBuilder:on_tick expects a function", 2)
  end
  self._ticker._on_tick[#self._ticker._on_tick + 1] = fn
end

function TickerBuilder:ports()
  return setmetatable({ _ticker = self._ticker }, TickerPorts)
end

function TickerBuilder:use(resource)
  return self._builder:use(resource)
end

function TickerBuilder:call(epoch)
  return self._builder:call(epoch)
end

function TickerBuilder:export(key, value)
  return self._builder:export(key, value)
end

function TickerBuilder:import(key)
  return self._builder:import(key)
end

function TickerBuilder:try_import(key)
  return self._builder:try_import(key)
end

function TickerBuilder:on_cleanup(fn)
  return self._builder:on_cleanup(fn)
end

function TickerBuilder:log(message)
  return self._builder:log(message)
end

function TickerPorts:has_pending()
  return self._ticker:has_pending()
end

function TickerPorts:peek_next()
  return self._ticker:peek_next()
end

function TickerPorts:pause()
  self._ticker:pause()
end

function TickerPorts:resume()
  self._ticker:resume()
end

function TickContext:tick_next()
  return self._ticker:tick_next()
end

return Ticker
