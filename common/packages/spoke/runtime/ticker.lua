local Epoch = require("common.packages.spoke.runtime.epoch")
local EpochClass = require("common.packages.spoke.runtime.epoch_class")
local EpochCursor = require("common.packages.spoke.runtime.epoch_cursor")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")

local ult = math.ult or function(a, b)
  if (a ~ b) < 0 then
    return a >= 0
  end
  return a < b
end

---@class Spoke.TickerClass
local Ticker = {}

---@class Spoke.Ticker: Spoke.Epoch
local methods = Ticker --[[@as table]]
methods.__index = methods

---@class Spoke.TickerInternal: Spoke.Ticker, Spoke.EpochInternal
---@field _pending_values Spoke.EpochInternal[]?
---@field _pending_count integer
---@field _on_tick (fun(context: Spoke.TickContext))[]
---@field _paused boolean
---@field _is_ticking boolean
---@field _in_on_tick boolean
---@field _did_continue boolean
---@field _last_ticked Spoke.EpochInternal?
---@field _pass_count integer
---@field _max_passes integer
---@field _guard_entry integer
---@field _bootstrap_active boolean
---@field _tick_context Spoke.TickContext?
---@field _ticker_ports Spoke.TickerPorts?
---@field _upstream_request (fun())?
local internal = Ticker --[[@as table]]
internal.__tostring = Epoch.__tostring
internal._default_name = "Ticker"
internal.is_ticker = true
internal.auto_arm_tick_after_init = false
setmetatable(Ticker, { __index = Epoch })

---@class Spoke.TickerBuilder
---@field private _builder Spoke.EpochBuilder
---@field private _ticker Spoke.TickerInternal
local TickerBuilder = {}
TickerBuilder.__index = TickerBuilder

---@class Spoke.TickerPorts
---@field private _ticker Spoke.Ticker
local TickerPorts = {}
TickerPorts.__index = TickerPorts

---@class Spoke.TickContext
---@field private _ticker Spoke.Ticker
local TickContext = {}
TickContext.__index = TickContext

local DEFAULT_MAX_PASSES = 1000

---@generic T
---@param value T
---@return T
local function identity(value)
  return value
end

---@param name string
---@param definition? Spoke.EpochDefinition
---@return table
function Ticker.extend(name, definition)
  return EpochClass.define(Ticker, name, definition, Epoch.__tostring)
end

---@param ... any
---@return Spoke.Ticker
function Ticker.new(...)
  return EpochClass.new_instance(Ticker, ...)
end

---@param s Spoke.TickerBuilder
---@return Spoke.Epoch
---@diagnostic disable-next-line: unused
function methods:bootstrap(s)
  local _ = s
  error("Ticker subclasses must implement bootstrap", 2)
end

---@param a Spoke.EpochInternal
---@param b Spoke.EpochInternal
---@return boolean
local function epoch_less(a, b)
  local da = a._cursor_depth
  local db = b._cursor_depth
  if da < 255 and db < 255 and a._tree == b._tree then
    local a_hi, b_hi = a._cursor_hi, b._cursor_hi
    if a_hi ~= b_hi then
      return ult(a_hi, b_hi)
    end
    local a_lo, b_lo = a._cursor_lo, b._cursor_lo
    if a_lo ~= b_lo then
      return ult(a_lo, b_lo)
    end
    return da < db
  end
  if a._tree == b._tree then
    return EpochCursor.compare(a, b) < 0
  end
  return a:compare_to(b) < 0
end

---@param ticker Spoke.TickerInternal
---@param value Spoke.EpochInternal
local function heap_insert(ticker, value)
  local values = ticker._pending_values --[[@as Spoke.EpochInternal[] ]]
  local count = ticker._pending_count + 1
  ticker._pending_count = count
  if count == 1 then
    values[1] = value
    return
  end
  local v_hi = value._cursor_hi
  local v_lo = value._cursor_lo
  local v_depth = value._cursor_depth
  local v_fast = v_depth < 255
  local index = count
  while index > 1 do
    local parent = index >> 1
    local pv = values[parent]
    local less
    if v_fast and pv._cursor_depth < 255 then
      local p_hi = pv._cursor_hi
      if v_hi ~= p_hi then
        less = ult(v_hi, p_hi)
      else
        local p_lo = pv._cursor_lo
        if v_lo ~= p_lo then
          less = ult(v_lo, p_lo)
        else
          less = v_depth < pv._cursor_depth
        end
      end
    else
      less = epoch_less(value, pv)
    end
    if not less then
      break
    end
    values[index] = pv
    index = parent
  end
  values[index] = value
end

---@param ticker Spoke.TickerInternal
---@return Spoke.EpochInternal
local function heap_pop(ticker)
  local values = ticker._pending_values --[[@as Spoke.EpochInternal[] ]]
  local count = ticker._pending_count
  local minimum = values[1]
  if count == 1 then
    values[1] = nil
    ticker._pending_count = 0
    return minimum
  end
  local last = values[count]
  values[count] = nil
  count = count - 1
  ticker._pending_count = count
  local l_hi = last._cursor_hi
  local l_lo = last._cursor_lo
  local l_depth = last._cursor_depth
  local l_fast = l_depth < 255
  local index = 1
  while true do
    local left = index + index
    if left > count then
      break
    end
    local smallest = left
    local sv = values[left]
    local s_hi = sv._cursor_hi
    local s_lo = sv._cursor_lo
    local s_depth = sv._cursor_depth
    local s_fast = s_depth < 255
    local right = left + 1
    if right <= count then
      local rv = values[right]
      local r_less
      local r_depth = rv._cursor_depth
      if r_depth < 255 and s_fast then
        local r_hi = rv._cursor_hi
        if r_hi ~= s_hi then
          r_less = ult(r_hi, s_hi)
        else
          local r_lo = rv._cursor_lo
          if r_lo ~= s_lo then
            r_less = ult(r_lo, s_lo)
          else
            r_less = r_depth < s_depth
          end
        end
      else
        r_less = epoch_less(rv, sv)
      end
      if r_less then
        smallest = right
        sv = rv
        s_hi = rv._cursor_hi
        s_lo = rv._cursor_lo
        s_depth = r_depth
        s_fast = r_depth < 255
      end
    end
    local s_less_last
    if s_fast and l_fast then
      if s_hi ~= l_hi then
        s_less_last = ult(s_hi, l_hi)
      elseif s_lo ~= l_lo then
        s_less_last = ult(s_lo, l_lo)
      else
        s_less_last = s_depth < l_depth
      end
    else
      s_less_last = epoch_less(sv, last)
    end
    if not s_less_last then
      break
    end
    values[index] = sv
    index = smallest
  end
  values[index] = last
  return minimum
end

---@param ticker Spoke.TickerInternal
local function run_on_tick_callbacks(ticker)
  local ctx = ticker._tick_context
  if not ctx then
    ctx = setmetatable({ _ticker = ticker }, TickContext)
    ticker._tick_context = ctx
  end
  for _, callback in ipairs(ticker._on_tick) do
    if not ticker._paused then
      callback(ctx)
    end
  end
end

---@param ticker Spoke.TickerInternal
local function assert_pass_advanced(ticker)
  if not ticker._did_continue and not ticker._paused then
    error("Ticker must tick_next() or pause() during on_tick")
  end
end

---@param ticker Spoke.TickerInternal
local function request_next_pass(ticker)
  if ticker:has_pending() and not ticker._paused then
    ticker:_request_upstream()
  end
end

---@param ticker Spoke.TickerInternal
local function run_on_tick_pass(ticker)
  run_on_tick_callbacks(ticker)
  assert_pass_advanced(ticker)
  request_next_pass(ticker)
end

---@param ticker Spoke.TickerInternal
---@return Spoke.EpochTickFn
local function make_tick_block(ticker)
  return function()
    if ticker._paused or not ticker:has_pending() then
      return
    end
    ticker._did_continue = false
    ticker._in_on_tick = true
    local tick_ok, tick_error = xpcall(run_on_tick_pass, identity, ticker)
    ticker._in_on_tick = false
    if not tick_ok then
      error(tick_error, 0)
    end
  end
end

---@param builder Spoke.EpochBuilder
---@return Spoke.EpochTickFn
function methods:init(builder)
  local this = self --[[@as Spoke.TickerInternal]]
  this._pending_values = {}
  this._pending_count = 0
  this._on_tick = {}
  this._paused = false
  this._is_ticking = false
  this._in_on_tick = false
  this._last_ticked = nil
  this._pass_count = 0
  this._max_passes = DEFAULT_MAX_PASSES
  this._guard_entry = -1
  this._bootstrap_active = true
  this._tick_context = setmetatable({ _ticker = this }, TickContext)
  local ticker_builder = setmetatable({
    _builder = builder,
    _ticker = this,
  }, TickerBuilder)
  local ok, root = xpcall(this.bootstrap, identity, this, ticker_builder)
  this._bootstrap_active = false
  if not ok then
    error(root, 0)
  end
  if type(root) ~= "table" or type((root --[[@as Spoke.EpochInternal]])._attach) ~= "function" then
    error("Ticker bootstrap must return an unattached Epoch", 2)
  end
  builder:call(root)

  return make_tick_block(this)
end

function internal:_request_upstream()
  if self._is_manual then
    return
  end
  local request = self._upstream_request
  if not request then
    local ticker = self
    request = function()
      if ticker._is_tree then
        ---@cast ticker Spoke.SpokeTreeInternal
        SpokeRuntime.schedule(ticker)
      elseif ticker._request_tick then
        ticker._request_tick()
      end
    end
    self._upstream_request = request
  end
  local frame = self._frame_handle
  if frame and frame:is_alive() then
    frame:on_pop_self(request)
  else
    request()
  end
end

---@param ticker Spoke.TickerInternal
---@return boolean
local function pending_has_live(ticker)
  local values = ticker._pending_values
  if not values then
    return false
  end
  while ticker._pending_count > 0 do
    local epoch = values[1]
    if epoch.is_detached or epoch.fault then
      heap_pop(ticker)
    else
      return true
    end
  end
  return false
end

---@param epoch Spoke.EpochInternal
function internal:_schedule(epoch)
  if self.is_detached or self.fault or epoch.is_detached or epoch.fault then
    return
  end
  if not self._pending_values then
    return
  end
  local had_pending = pending_has_live(self)
  heap_insert(self, epoch)
  if not self._is_ticking and not had_pending and not self._paused then
    self:_request_upstream()
  end
end

---@return boolean
function methods:has_pending()
  return pending_has_live(self --[[@as Spoke.TickerInternal]])
end

---@return Spoke.Epoch?
function methods:peek_next()
  local this = self --[[@as Spoke.TickerInternal]]
  if not pending_has_live(this) then
    return nil
  end
  return this._pending_values[1]
end

---@param ticker Spoke.TickerInternal
local function reset_loop_guard(ticker)
  ticker._last_ticked = nil
  ticker._pass_count = 0
end

---@param ticker Spoke.TickerInternal
---@param next_epoch Spoke.EpochInternal
local function check_loop_guard(ticker, next_epoch)
  local entry = SpokeRuntime._entry_count
  if entry ~= ticker._guard_entry then
    ticker._guard_entry = entry
    reset_loop_guard(ticker)
  end
  if ticker._last_ticked then
    local went_backwards
    if ticker._last_ticked == next_epoch then
      went_backwards = not next_epoch._is_ticker
    else
      went_backwards = epoch_less(next_epoch, ticker._last_ticked)
    end
    if went_backwards then
      ticker._pass_count = ticker._pass_count + 1
    end
  end
  ticker._last_ticked = next_epoch
  if ticker._max_passes > 0 and ticker._pass_count > ticker._max_passes then
    reset_loop_guard(ticker)
    error("Exceed oscillation limit - possible infinite loop", 0)
  end
end

---@return Spoke.Epoch
function methods:tick_next()
  local this = self --[[@as Spoke.TickerInternal]]
  if not this._in_on_tick then
    error("tick_next() must be called from within an on_tick block", 2)
  end
  if not pending_has_live(this) then
    error("Ticker has no pending epochs", 2)
  end
  this._did_continue = true
  check_loop_guard(this, this._pending_values[1])
  local epoch = heap_pop(this)
  epoch:_tick()
  if not pending_has_live(this) then
    reset_loop_guard(this)
  end
  return epoch
end

function internal:_flush_all_pending()
  local values = self._pending_values
  if not values then
    return
  end
  while self._pending_count > 0 do
    local head = values[1]
    if head.is_detached or head.fault then
      heap_pop(self)
    else
      self._did_continue = true
      check_loop_guard(self, head)
      local epoch = heap_pop(self)
      epoch:_tick()
    end
  end
  reset_loop_guard(self)
end

function methods:pause()
  local this = self --[[@as Spoke.TickerInternal]]
  if this._paused then
    return
  end
  this._paused = true
end

function methods:resume()
  local this = self --[[@as Spoke.TickerInternal]]
  if not this._paused then
    return
  end
  this._paused = false
  if this:has_pending() and not this._is_ticking then
    this:_request_upstream()
  end
end

function internal:_discard_pending()
  local values = self._pending_values
  if not values then
    return
  end
  while self._pending_count > 0 do
    local epoch = heap_pop(self)
    epoch._is_pending = false
    if type(epoch._discard_pending) == "function" then
      epoch:_discard_pending()
    end
  end
end

function internal:_clear_pending()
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

---@param fn fun(context: Spoke.TickContext)
function TickerBuilder:on_tick(fn)
  self:_assert_bootstrap()
  if type(fn) ~= "function" then
    error("TickerBuilder:on_tick expects a function", 2)
  end
  self._ticker._on_tick[#self._ticker._on_tick + 1] = fn
end

---@param max_passes integer
function TickerBuilder:loop_guard(max_passes)
  self:_assert_bootstrap()
  self._ticker._max_passes = max_passes
end

---@return Spoke.TickerPorts
function TickerBuilder:ports()
  local ticker = self._ticker
  local ports = ticker._ticker_ports
  if not ports then
    ports = setmetatable({ _ticker = ticker }, TickerPorts)
    ticker._ticker_ports = ports
  end
  return ports
end

---@generic T: Spoke.Disposable
---@param resource T
---@return T
function TickerBuilder:use(resource)
  return self._builder:use(resource)
end

---@generic T: Spoke.Epoch
---@param epoch T
---@return T
function TickerBuilder:call(epoch)
  return self._builder:call(epoch)
end

---@generic T
---@param key string
---@param value T
---@return T
function TickerBuilder:export(key, value)
  return self._builder:export(key, value)
end

---@param key string
---@return any
function TickerBuilder:import(key)
  return self._builder:import(key)
end

---@param key string
---@return boolean found
---@return any value
function TickerBuilder:try_import(key)
  return self._builder:try_import(key)
end

---@param fn fun()
function TickerBuilder:on_cleanup(fn)
  self._builder:on_cleanup(fn)
end

---@param message any
function TickerBuilder:log(message)
  self._builder:log(message)
end

---@return boolean
function TickerPorts:has_pending()
  return self._ticker:has_pending()
end

---@return Spoke.Epoch?
function TickerPorts:peek_next()
  return self._ticker:peek_next()
end

function TickerPorts:pause()
  self._ticker:pause()
end

function TickerPorts:resume()
  self._ticker:resume()
end

---@return Spoke.Epoch
function TickContext:tick_next()
  return self._ticker:tick_next()
end

return Ticker
