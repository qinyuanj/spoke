local PackedTreeCoords = require("src.spoke.runtime.packed_tree_coords")
local SpokeHandle = require("src.spoke.runtime.spoke_handle")
local SpokeException = require("src.spoke.runtime.spoke_exception")
local SpokeError = require("src.spoke.runtime.spoke_error")
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime")

local Epoch = {}
Epoch.__index = Epoch
Epoch._log_error = function(message, error_value)
  SpokeError.log(message, error_value)
end
Epoch._log = function(message, error_value)
  SpokeError.log(message, error_value)
end

local Builder = {}
Builder.__index = Builder

local Ports = {}
Ports.__index = Ports

local function identity_error(value)
  return value
end

local function log_cleanup_error(epoch, message, error_value)
  local tree = epoch._tree
  if tree and tree ~= epoch and type(tree._log_error) == "function" then
    tree:_log_error(message, error_value)
  else
    Epoch._log_error(message, error_value)
  end
end

local function wrap_fault(epoch, phase, error_value)
  if SpokeException.is(error_value) then
    return error_value
  end
  return SpokeException.new(
    "Uncaught Exception in " .. phase,
    error_value,
    epoch,
    phase,
    SpokeRuntime.snapshot_frames())
end

local function assert_active(builder)
  if not builder._active
    or not builder._frame_handle
    or not builder._frame_handle:is_top() then
    error("Tried to mutate an Epoch that's been sealed for further changes.", 3)
  end
end

local function compare_cursors(a, b)
  if rawequal(a, b) then
    return 0
  end
  local length_a = a._depth
  local length_b = b._depth
  local component_a = a._tick_index or -1
  local component_b = b._tick_index or -1

  for _ = length_a, length_b + 1, -1 do
    component_a = a._coord_index
    a = a._parent
  end
  for _ = length_b, length_a + 1, -1 do
    component_b = b._coord_index
    b = b._parent
  end
  while not rawequal(a, b) do
    component_a = a._coord_index
    component_b = b._coord_index
    a = a._parent
    b = b._parent
  end

  if component_a ~= component_b then
    return component_a < component_b and -1 or 1
  end
  return length_a < length_b and -1 or 1
end

local function new_instance(class, ...)
  local self = setmetatable({
    name = class._default_name or "Epoch",
    is_detached = false,
    fault = nil,
    _attachments = {},
    _attached = false,
    _tick_index = -1,
    _frame_depth = 0,
    _detach_requested = false,
    _is_ticker = class.is_ticker == true,
    _auto_arm_tick_after_init = class.auto_arm_tick_after_init ~= false,
  }, class)
  local args = { ... }
  if type(args[1]) == "string" then
    self.name = table.remove(args, 1)
  end
  if type(class.constructor) == "function" then
    class.constructor(self, table.unpack(args))
  end
  return self
end

function Epoch.new(name)
  return new_instance(Epoch, name)
end

function Epoch.extend(name, definition)
  local class = {
    _default_name = name,
    __tostring = Epoch.__tostring,
  }
  class.__index = class
  setmetatable(class, { __index = Epoch })
  for key, value in pairs(definition or {}) do
    class[key] = value
  end
  function class.new(...)
    return new_instance(class, ...)
  end
  return class
end

-- Internal class-construction seam used by Ticker and SpokeTree. Keeping it on
-- Epoch lets those modules inherit the exact instance initialization rules.
Epoch._new_instance = new_instance

function Epoch:init()
  return nil
end

-- Base comparison implementation, kept as a separate method so callers can
-- reach epoch ordering through a colon call even when a subclass (SpokeTree)
-- overrides compare_to with a scheduler-specific contract. Upstream tests
-- express the same dispatch with `(epoch as Epoch).CompareTo(other)`.
function Epoch:_compare_to(other)
  if self._tree ~= other._tree then
    if self._tree and type(self._tree.compare_to) == "function" then
      return self._tree:compare_to(other._tree)
    end
    return 0
  end
  if self._tick_cursor:is_valid() and other._tick_cursor:is_valid() then
    return self._tick_cursor:compare_to(other._tick_cursor)
  end
  return compare_cursors(self, other)
end

function Epoch:compare_to(other)
  return self:_compare_to(other)
end

function Epoch:__tostring()
  return self.name or "Epoch"
end

function Builder:_new(owner, frame_handle)
  return setmetatable({
    _owner = owner,
    _active = true,
    _frame_handle = frame_handle,
    _ports = nil,
  }, self)
end

function Builder:call(child)
  assert_active(self)
  if type(child) ~= "table" or type(child._attach) ~= "function" then
    error("EpochBuilder:call expects an unattached Epoch", 2)
  end
  if child._attached then
    error("Tried to attach an epoch which was already attached", 2)
  end

  local owner = self._owner
  owner._attachments[#owner._attachments + 1] = {
    kind = "call",
    value = child,
  }
  local child_ticker = owner._is_ticker and owner or owner._ticker
  child:_attach(owner, #owner._attachments - 1, child_ticker, nil, owner._tree)
  return child
end

function Builder:on_cleanup(fn)
  assert_active(self)
  if type(fn) ~= "function" then
    error("EpochBuilder:on_cleanup expects a function", 2)
  end
  self._owner._attachments[#self._owner._attachments + 1] = {
    kind = "cleanup",
    value = fn,
  }
end

function Builder:use(resource)
  assert_active(self)
  local resource_type = type(resource)
  if resource_type ~= "function"
    and (resource_type ~= "table" or type(resource.dispose) ~= "function") then
    error("EpochBuilder:use expects a disposable resource", 2)
  end
  self._owner._attachments[#self._owner._attachments + 1] = {
    kind = SpokeHandle.is(resource) and "handle" or "use",
    value = resource,
  }
  return resource
end

function Builder:ports()
  assert_active(self)
  if not self._ports then
    self._ports = setmetatable({ _owner = self._owner }, Ports)
  end
  return self._ports
end

function Builder:log(message)
  assert_active(self)
  -- Port of upstream EpochBuilder.Log: mount a LambdaEpoch child so the log
  -- is a visible structural node in the tree, and emit the message together
  -- with the current tree trace (SpokeIntrospect). Required lazily:
  -- LambdaEpoch extends Epoch, so requiring it at load time would cycle.
  local LambdaEpoch = require("src.spoke.runtime.lambda_epoch")
  local SpokeIntrospect = require("src.spoke.runtime.spoke_introspect")
  self:call(LambdaEpoch.new("Log: " .. tostring(message), function(log_s)
    local found, logger = log_s:try_import("logger")
    local text = tostring(message) .. "\n\n"
      .. SpokeIntrospect.tree_trace(SpokeRuntime.snapshot_frames())
    pcall(function()
      if found and type(logger) == "table" and type(logger.log) == "function" then
        logger:log(text)
      else
        Epoch._log(text)
      end
    end)
    -- Intentionally swallow logger errors on both paths: a failing logger must
    -- not fault the epoch that merely emitted a structural log record.
    return nil
  end))
end

function Ports:request_tick()
  local owner = self._owner
  local frame = owner._frame_handle
  if frame and frame:is_alive() then
    frame:on_pop_self(owner._request_tick)
  else
    owner:_request_tick()
  end
end

local function assert_export_key(key)
  if type(key) ~= "string" or key == "" then
    error("EpochBuilder export keys must be non-empty strings", 3)
  end
end

function Builder:export(key, value)
  assert_active(self)
  assert_export_key(key)
  self._owner._attachments[#self._owner._attachments + 1] = {
    kind = "export",
    key = key,
    value = value,
  }
  return value
end

function Builder:try_import(key)
  assert_active(self)
  assert_export_key(key)
  local epoch = self._owner
  local limit = #epoch._attachments
  while epoch do
    for index = limit, 1, -1 do
      local record = epoch._attachments[index]
      if record.kind == "export" and record.key == key then
        return true, record.value
      end
    end
    limit = epoch._import_index + 1
    epoch = epoch._parent
  end
  return false, nil
end

function Builder:import(key)
  local found, value = self:try_import(key)
  if found then
    return value
  end
  error("Failed to import: " .. tostring(key), 2)
end

function Epoch:_attach(parent, index, ticker, services, tree)
  if self._attached then
    error("Tried to attach an epoch which was already attached", 2)
  end
  self._parent = parent
  self._coord_index = index
  self._import_index = parent and (#parent._attachments - 1) or -1
  self._depth = parent and parent._depth + 1 or 0
  self._coords = parent and parent._coords:extend(index) or PackedTreeCoords.ROOT
  self._tick_cursor = self._coords
  self._ticker = ticker
  self._tree = tree or (parent and parent._tree) or self
  self._attached = true
  self.is_detached = false
  self._is_pending = false
  self._request_tick = function()
    if self.is_detached
      or self._detaching
      or self._detach_requested
      or self.fault
      or self._is_pending then
      return
    end
    self._is_pending = true
    local target = self._ticker
    if target and type(target._schedule) == "function" then
      target:_schedule(self)
      return
    end
    -- No ticker: fall back to the owning tree. A root tree must instead be
    -- routed to the runtime scheduler (like Ticker:_request_upstream);
    -- inserting the tree into its own pending heap would tick it as if it
    -- were a plain epoch (compare_to/_tick on itself). Manual trees are
    -- driven explicitly, so a self-tick request has nothing to do.
    if self._is_tree then
      if not self._is_manual then
        SpokeRuntime.schedule(self)
      end
      return
    end
    local owner = self._tree
    if owner and type(owner._schedule) == "function" then
      owner:_schedule(self)
    end
  end

  local service_keys = {}
  self._frame_depth = self._frame_depth + 1
  local frame = SpokeRuntime.push({
    type = "Init",
    epoch = self,
    phase = "Init",
  })
  self._frame_handle = frame
  local builder = Builder:_new(self, frame)
  local ok, result = xpcall(function()
    if services then
      for key in pairs(services) do
        assert_export_key(key)
        service_keys[#service_keys + 1] = key
      end
      table.sort(service_keys)
    end
    for _, key in ipairs(service_keys) do
      self._attachments[#self._attachments + 1] = {
        kind = "export",
        key = key,
        value = services[key],
      }
    end
    local init_result = self:init(builder)
    if init_result ~= nil and type(init_result) ~= "function" then
      -- Fail fast at attach time instead of surfacing as an obscure
      -- "attempt to call" error on the first tick.
      error("Epoch init must return a tick function or nil, got " .. type(init_result), 0)
    end
    return init_result
  end, identity_error)
  builder._active = false
  self._frame_depth = self._frame_depth - 1
  if not ok then
    self.fault = wrap_fault(self, "Init", result)
    if self._detach_requested then
      self._detach_requested = false
      frame:on_pop_self(function()
        self:_perform_detach()
      end)
    end
    SpokeRuntime.pop()
    error(self.fault, 0)
  end
  self._tick_block = result
  self._tick_index = #self._attachments
  self._tick_cursor = self._coords:extend(self._tick_index)
  if self._detach_requested then
    self._detach_requested = false
    frame:on_pop_self(function()
      self:_perform_detach()
    end)
  elseif self._auto_arm_tick_after_init then
    frame:on_pop_self(function()
      self:_request_tick()
    end)
  end
  SpokeRuntime.pop()
end

function Epoch:_detach_from(index)
  local floor = math.max(index or 0, 0)
  while #self._attachments > floor do
    local record = table.remove(self._attachments)
    if record.kind == "cleanup" then
      local ok, error_value = pcall(record.value)
      if not ok then
        log_cleanup_error(self, "Cleanup failed in '" .. tostring(self) .. "'", error_value)
      end
    elseif record.kind == "call" then
      local ok, error_value = pcall(function()
        record.value:detach()
      end)
      if not ok then
        log_cleanup_error(
          self,
          "Failed to cleanup child of '" .. tostring(self) .. "'",
          error_value)
      end
    elseif record.kind == "use" or record.kind == "handle" then
      local ok, error_value
      if type(record.value) == "function" then
        ok, error_value = pcall(record.value)
      else
        ok, error_value = pcall(function()
          record.value:dispose()
        end)
      end
      if not ok then
        log_cleanup_error(self, "Dispose failed in '" .. tostring(self) .. "'", error_value)
      end
    end
  end
end

function Epoch:_perform_detach()
  if self.is_detached or not self._attached or self._detaching then
    return
  end
  self._detaching = true
  self:_detach_from(0)
  if type(self._discard_pending) == "function" then
    self:_discard_pending()
  end
  self.is_detached = true
  self._is_pending = false
  self._detaching = false
end

function Epoch:_tick()
  if self.is_detached or self.fault then
    return
  end
  self._is_pending = false
  if self._is_ticker then
    -- Upstream isTicking spans the whole Tick frame, including the rollback
    -- cleanup at the top; schedules made there must not re-request upstream
    -- (the current pass absorbs them).
    self._is_ticking = true
  end
  self._frame_depth = self._frame_depth + 1
  local frame = SpokeRuntime.push({
    type = "Tick",
    epoch = self,
    phase = "Tick",
  })
  self._frame_handle = frame
  local builder = Builder:_new(self, frame)
  local ok, result = xpcall(function()
    self:_detach_from(self._tick_index)
    if self._tick_block then
      return self._tick_block(builder)
    end
  end, identity_error)
  builder._active = false
  if self._is_ticker then
    self._is_ticking = false
  end
  self._frame_depth = self._frame_depth - 1
  if not ok then
    self.fault = wrap_fault(self, "Tick", result)
    if self._detach_requested then
      self._detach_requested = false
      frame:on_pop_self(function()
        self:_perform_detach()
      end)
    end
    SpokeRuntime.pop()
    error(self.fault, 0)
  end
  if self._detach_requested then
    self._detach_requested = false
    frame:on_pop_self(function()
      self:_perform_detach()
    end)
  end
  SpokeRuntime.pop()
end

function Epoch:_refresh_coords()
  self._coords = self._parent
      and self._parent._coords:extend(self._coord_index)
    or PackedTreeCoords.ROOT
  self._tick_cursor = self._tick_index >= 0
      and self._coords:extend(self._tick_index)
    or self._coords
  for _, record in ipairs(self._attachments) do
    if record.kind == "call" then
      record.value:_refresh_coords()
    end
  end
end

function Epoch:_reindex(index)
  self._coord_index = index
  self:_refresh_coords()
end

function Epoch:_get_parent()
  return self._parent
end

function Epoch:_get_ticker()
  return self._ticker
end

function Epoch:_set_fault(fault)
  self.fault = fault
end

function Epoch:_get_children(store)
  store = store or {}
  for _, record in ipairs(self._attachments) do
    if record.kind == "call" then
      store[#store + 1] = record.value
    end
  end
  return store
end

function Epoch:detach()
  if self.is_detached or not self._attached then
    return
  end
  if self._frame_depth > 0 then
    self._detach_requested = true
    return
  end
  self:_perform_detach()
end

return Epoch
