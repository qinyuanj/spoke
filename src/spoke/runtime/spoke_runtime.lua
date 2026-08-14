local Heap = require("src.spoke.runtime.heap")
local SpokeError = require("src.spoke.runtime.spoke_error")

local SpokeRuntime = {
  frames = {},
  _frame_aux = {},
  _clock = 0,
  _scheduled_trees = nil,
  _boosted_trees = {},
  _hold_count = 0,
  _flush_layer = math.huge,
  _flush_depth = 0,
}
SpokeRuntime._frames = SpokeRuntime.frames
SpokeRuntime.FrameKind = {
  None = "None",
  Init = "Init",
  Tick = "Tick",
  Dock = "Dock",
  Bootstrap = "Bootstrap",
}

local Handle = {}
Handle.__index = Handle

local function identity(value)
  return value
end

local function tree_compare(a, b)
  if a._flush_layer ~= b._flush_layer then
    return a._flush_layer < b._flush_layer and -1 or 1
  end
  local a_boosted = SpokeRuntime._boosted_trees[a] == true
  local b_boosted = SpokeRuntime._boosted_trees[b] == true
  if a_boosted ~= b_boosted then
    return a_boosted and -1 or 1
  end
  if a._timestamp ~= b._timestamp then
    return a._timestamp < b._timestamp and -1 or 1
  end
  return 0
end

SpokeRuntime._scheduled_trees = Heap.new(tree_compare)

function SpokeRuntime.next_timestamp()
  local timestamp = SpokeRuntime._clock
  SpokeRuntime._clock = timestamp + 1
  return timestamp
end

function SpokeRuntime.push(frame)
  frame = frame or {}
  frame.type = frame.type or frame.kind or "None"
  frame.kind = frame.kind or frame.type
  local index = #SpokeRuntime.frames + 1
  local version = SpokeRuntime._clock
  SpokeRuntime._clock = version + 1
  SpokeRuntime.frames[index] = frame
  SpokeRuntime._frame_aux[index] = {
    version = version,
    on_pop = nil,
  }
  return setmetatable({
    _runtime = SpokeRuntime,
    _index = index,
    _version = version,
  }, Handle)
end

function SpokeRuntime.pop()
  local frames = SpokeRuntime.frames
  local index = #frames
  if index == 0 then
    error("SpokeRuntime frame stack is empty", 2)
  end
  local aux = SpokeRuntime._frame_aux[index]
  frames[index] = nil
  SpokeRuntime._frame_aux[index] = nil
  local actions = aux.on_pop
  if actions then
    for _, action in ipairs(actions) do
      action()
    end
  end
end

function SpokeRuntime.snapshot_frames()
  local snapshot = {}
  for index, frame in ipairs(SpokeRuntime.frames) do
    snapshot[index] = {
      epoch = frame.epoch,
      type = frame.type,
      kind = frame.kind,
      phase = frame.phase,
    }
  end
  return snapshot
end

function SpokeRuntime.current_handle()
  local index = #SpokeRuntime.frames
  if index == 0 then
    return nil
  end
  local aux = SpokeRuntime._frame_aux[index]
  return setmetatable({
    _runtime = SpokeRuntime,
    _index = index,
    _version = aux.version,
  }, Handle)
end

function SpokeRuntime.defer_current(fn)
  local handle = SpokeRuntime.current_handle()
  if handle then
    handle:on_pop_self(fn)
  else
    fn()
  end
end

function Handle:is_alive()
  local runtime = self._runtime
  local aux = runtime._frame_aux[self._index]
  return aux ~= nil
    and aux.version == self._version
    and runtime.frames[self._index] ~= nil
end

function Handle:is_top()
  return self:is_alive() and self._index == #self._runtime.frames
end

function Handle:frame()
  if self:is_alive() then
    return self._runtime.frames[self._index]
  end
  return nil
end

function Handle:on_pop_self(fn)
  if type(fn) ~= "function" then
    error("SpokeRuntime frame action must be a function", 2)
  end
  if not self:is_alive() then
    fn()
    return
  end
  local aux = self._runtime._frame_aux[self._index]
  aux.on_pop = aux.on_pop or {}
  aux.on_pop[#aux.on_pop + 1] = fn
end

function SpokeRuntime.batch(fn)
  if type(fn) ~= "function" then
    error("SpokeRuntime.batch expects a function", 2)
  end
  SpokeRuntime._hold_count = SpokeRuntime._hold_count + 1
  local ok, error_value = xpcall(fn, identity)
  SpokeRuntime._hold_count = SpokeRuntime._hold_count - 1
  if SpokeRuntime._hold_count == 0 then
    SpokeRuntime.try_flush()
  end
  if not ok then
    error(error_value, 0)
  end
end

function SpokeRuntime._log(message, cause)
  SpokeError.log(message, cause)
end

function SpokeRuntime._has_pending()
  local queue = SpokeRuntime._scheduled_trees
  while queue:count() > 0 do
    local tree = queue:peek_min()
    if tree.is_detached or tree.fault then
      queue:remove_min()
      tree._runtime_pending = false
      if type(tree._discard_pending) == "function" then
        tree:_discard_pending()
      end
    else
      return true
    end
  end
  return false
end

local function may_flush_tree(tree)
  if tree._bootstrapping then
    return false
  end
  local current_layer = SpokeRuntime._flush_layer
  if SpokeRuntime._boosted_trees[tree] then
    return tree._flush_layer <= current_layer
  end
  return tree._flush_layer < current_layer
end

function SpokeRuntime.schedule(tree)
  if not tree or tree.is_detached or tree.fault then
    return
  end
  if not tree._runtime_pending then
    tree._runtime_pending = true
    SpokeRuntime._scheduled_trees:insert(tree)
  end
  SpokeRuntime.try_flush()
end

function SpokeRuntime.try_scoped_layer_boost(tree)
  local handle = SpokeRuntime.current_handle()
  if not handle or tree._flush_layer > SpokeRuntime._flush_layer then
    return
  end
  if SpokeRuntime._boosted_trees[tree] then
    return
  end
  SpokeRuntime._boosted_trees[tree] = true
  handle:on_pop_self(function()
    SpokeRuntime._boosted_trees[tree] = nil
    SpokeRuntime._scheduled_trees:rebuild()
  end)
end

function SpokeRuntime.tick_tree(tree)
  local previous_layer = SpokeRuntime._flush_layer
  SpokeRuntime._flush_layer = math.min(previous_layer, tree._flush_layer)
  local ok, error_value = xpcall(function()
    tree:_tick()
  end, identity)
  SpokeRuntime._flush_layer = previous_layer
  if not ok then
    SpokeRuntime._log("Uncaught Spoke error", error_value)
  end
  if #SpokeRuntime.frames == 0 and SpokeRuntime._flush_depth == 0 then
    SpokeRuntime.try_flush()
  end
end

function SpokeRuntime.try_flush()
  if SpokeRuntime._hold_count > 0 then
    return
  end

  SpokeRuntime._flush_depth = SpokeRuntime._flush_depth + 1
  local previous = nil
  local pass_count = 0
  while SpokeRuntime._has_pending() do
    local tree = SpokeRuntime._scheduled_trees:peek_min()
    if not may_flush_tree(tree) then
      SpokeRuntime._flush_depth = SpokeRuntime._flush_depth - 1
      return
    end
    if previous and tree_compare(previous, tree) > 0 then
      pass_count = pass_count + 1
    end
    if pass_count >= 100 then
      SpokeRuntime._log(
        "SpokeRuntime exceeded oscillation limit; pending trees were cleared",
        tree)
      while SpokeRuntime._scheduled_trees:count() > 0 do
        local pending = SpokeRuntime._scheduled_trees:remove_min()
        pending._runtime_pending = false
        if type(pending._discard_pending) == "function" then
          pending:_discard_pending()
        end
      end
      SpokeRuntime._flush_depth = SpokeRuntime._flush_depth - 1
      return
    end
    previous = tree
    SpokeRuntime._scheduled_trees:remove_min()
    tree._runtime_pending = false
    SpokeRuntime.tick_tree(tree)
  end
  SpokeRuntime._flush_depth = SpokeRuntime._flush_depth - 1
end

-- Tests and host adapters may need to discard stale global scheduler state after
-- tearing down a whole embedding. Normal callers should not need this.
function SpokeRuntime._reset_for_tests()
  SpokeRuntime.frames = {}
  SpokeRuntime._frames = SpokeRuntime.frames
  SpokeRuntime._frame_aux = {}
  SpokeRuntime._clock = 0
  while SpokeRuntime._scheduled_trees:count() > 0 do
    local tree = SpokeRuntime._scheduled_trees:remove_min()
    tree._runtime_pending = false
    if type(tree._discard_pending) == "function" then
      tree:_discard_pending()
    end
  end
  SpokeRuntime._boosted_trees = {}
  SpokeRuntime._hold_count = 0
  SpokeRuntime._flush_layer = math.huge
  SpokeRuntime._flush_depth = 0
end

return SpokeRuntime
