local Epoch = require("src.spoke.runtime.epoch")
local Ticker = require("src.spoke.runtime.ticker")
local SpokeException = require("src.spoke.runtime.spoke_exception")
local SpokeError = require("src.spoke.runtime.spoke_error")
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime")

local SpokeTree = {}
SpokeTree.__index = SpokeTree
SpokeTree.__tostring = Epoch.__tostring
SpokeTree._default_name = "SpokeTree"
SpokeTree.is_ticker = true
SpokeTree.auto_arm_tick_after_init = false
setmetatable(SpokeTree, { __index = Ticker })

local function identity(value)
  return value
end

local function create(name, root, mode, layer, services)
  if type(root) ~= "table" or type(root._attach) ~= "function" then
    error("SpokeTree.spawn expects an unattached Epoch root", 2)
  end
  local tree = Epoch._new_instance(
    SpokeTree,
    name,
    root,
    mode,
    layer,
    services)
  tree._bootstrapping = true
  tree._timestamp = SpokeRuntime.next_timestamp()
  SpokeRuntime.try_scoped_layer_boost(tree)
  SpokeRuntime.push({
    type = "Bootstrap",
    epoch = tree,
    phase = "Bootstrap",
  })
  local ok, error_value = xpcall(function()
    tree:_attach(nil, 0, nil, services, tree)
  end, identity)
  tree._bootstrapping = false
  if ok and mode == "Auto" then
    SpokeRuntime.try_flush()
  end
  SpokeRuntime.pop()
  if not ok then
    tree:_log_error("[SpokeTree] uncaught error in bootstrap", error_value)
  end
  if mode == "Auto" then
    SpokeRuntime.try_flush()
  end
  return tree
end

function SpokeTree:constructor(root, mode, layer, services)
  self.main = root
  self.flush_mode = mode or "Auto"
  self._flush_layer = layer or 0
  self.flush_layer = self._flush_layer
  self._is_tree = true
  self._is_manual = self.flush_mode == "Manual"
  -- Note: `x and nil or "flush"` would always yield "flush" (true and nil is
  -- nil, then nil or "flush" wins); manual trees must stay inert until driven.
  self._command = not self._is_manual and "flush" or nil
  self._driving = false
  self._logger = nil
  self._ports = nil
  self._timestamp = nil
  self._runtime_pending = false
end

function SpokeTree.new(first, second, third, fourth, fifth)
  if type(first) == "string" then
    return create(first, second, third or "Auto", fourth or 0, fifth)
  end
  return create("SpokeTree", first, second or "Auto", third or 0, fourth)
end

function SpokeTree.spawn(first, second, third)
  local name, root, services
  if type(first) == "string" then
    name, root, services = first, second, third
  else
    name, root, services = "SpokeTree", first, second
  end
  return create(name, root, "Auto", 0, services)
end

function SpokeTree.spawn_eager(first, second, third)
  local name, root, services
  if type(first) == "string" then
    name, root, services = first, second, third
  else
    name, root, services = "SpokeTree (Eager)", first, second
  end
  return create(name, root, "Auto", -1, services)
end

function SpokeTree.spawn_manual(first, second, third)
  local name, root, services
  if type(first) == "string" then
    name, root, services = first, second, third
  else
    name, root, services = "SpokeTree (Manual)", first, second
  end
  return create(name, root, "Manual", -math.maxinteger, services)
end

function SpokeTree:bootstrap(s)
  local found, logger = s:try_import("logger")
  if found then
    self._logger = logger
  end
  self._ports = s:ports()
  s:on_tick(function(context)
    self:_drive_pending(context)
  end)
  return self.main
end

function SpokeTree:compare_to(other)
  if self._flush_layer ~= other._flush_layer then
    return self._flush_layer < other._flush_layer and -1 or 1
  end
  if self._timestamp ~= other._timestamp then
    return self._timestamp < other._timestamp and -1 or 1
  end
  return 0
end

function SpokeTree:_log_error(message, error_value)
  local logger = self._logger
  if type(logger) == "table" and type(logger.error) == "function" then
    pcall(function()
      logger:error(message .. "\n" .. tostring(error_value))
    end)
  else
    SpokeError.log(message, error_value)
  end
end

function SpokeTree:_drive_pending(context)
  if not self._command then
    return
  end
  local previous = nil
  local pass_count = 0
  while self:has_pending() do
    if pass_count >= 1000 then
      local fault = SpokeException.new(
        "Exceed oscillation limit - possible infinite loop",
        "tree flush guard",
        self,
        "Tick",
        SpokeRuntime.snapshot_frames())
      self.fault = fault
      self:_clear_pending()
      self:_log_error("[SpokeTree] flush stopped", fault)
      return
    end
    local next_epoch = self:peek_next()
    if previous and previous:compare_to(next_epoch) > 0 then
      pass_count = pass_count + 1
    end
    previous = next_epoch
    local ok, error_value = xpcall(function()
      context:tick_next()
    end, identity)
    if not ok then
      if SpokeException.is(error_value) then
        self.fault = error_value
        self:_clear_pending()
        self:_log_error("[SpokeTree] flush error", error_value)
        return
      end
      error(error_value, 0)
    end
    if self._command == "tick" then
      return
    end
  end
end

function SpokeTree:_drive_manual(command)
  if self.flush_mode ~= "Manual" then
    error("Only Manual trees can be explicitly driven", 2)
  end
  if self._driving then
    error("Re-entrant flush detected", 2)
  end
  if self.is_detached then
    return
  end
  self._driving = true
  self._command = command
  SpokeRuntime.tick_tree(self)
  self._command = nil
  self._driving = false
end

function SpokeTree:flush()
  self:_drive_manual("flush")
end

function SpokeTree:tick()
  self:_drive_manual("tick")
end

function SpokeTree:dispose()
  self:detach()
end

return SpokeTree
