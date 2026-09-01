-- SpokeIntrospect: structural introspection for debugging reactive trees,
-- porting upstream SpokeIntrospect's TreeTrace/FrameTrace rendering. The
-- epoch hooks (_get_children / _get_parent) already exist on every epoch;
-- this module is the user-facing renderer built on them.

local SpokeIntrospect = {}

local FRAME_TRACE_HEADER = "<------------ Spoke Frame Trace ------------>"
local TREE_TRACE_HEADER = "<------------ Spoke Tree Trace ------------>"
local TREE_SIZE_THRESHOLD = 50

-- Direct children of an epoch, delegated to the internal _get_children hook
-- (Dock overrides it to walk slot children). Every real Epoch provides the
-- hook, so there is deliberately no attachment-walking fallback; duck-typed
-- callers without the hook simply contribute no children.
function SpokeIntrospect.get_children(epoch, store)
  store = store or {}
  if type(epoch._get_children) == "function" then
    return epoch:_get_children(store)
  end
  return store
end

function SpokeIntrospect.get_parent(epoch)
  if type(epoch._get_parent) == "function" then
    return epoch:_get_parent()
  end
  return epoch._parent
end

local function frame_kind(frame)
  return frame.type or frame.kind or "None"
end

local function epoch_type_name(epoch)
  if type(epoch) ~= "table" then
    return "<unknown>"
  end
  local metatable = getmetatable(epoch)
  if type(metatable) ~= "table" then
    return "<unknown>"
  end
  -- Base Epoch has no _default_name; every extended class sets one.
  return metatable._default_name or "Epoch"
end

local function epoch_frame_name(epoch)
  if epoch == nil then
    return "<null>"
  end
  return tostring(epoch)
end

local function append_fault_suffix(label, epoch)
  if type(epoch) == "table" and epoch.fault ~= nil then
    label = label .. " [Faulted: " .. tostring(epoch.fault.cause) .. "]"
  end
  return label
end

-- Frame trace: one numbered line per frame, outermost first, 0-based and
-- right-aligned to the digit count of the frame count. Accepts the snapshot
-- from SpokeRuntime.snapshot_frames().
function SpokeIntrospect.stack_trace(frames)
  frames = frames or {}
  if #frames == 0 then
    return "(empty)"
  end

  local width = #tostring(#frames)
  local lines = {}
  for index, frame in ipairs(frames) do
    local epoch = frame.epoch
    local label = string.format(
      "%s: %s %s <%s>",
      string.format("%" .. width .. "d", index - 1),
      frame_kind(frame),
      epoch_frame_name(epoch),
      epoch_type_name(epoch))
    lines[index] = append_fault_suffix(label, epoch)
  end
  return table.concat(lines, "\n")
end

-- Compatibility alias kept for callers of the original #35 implementation;
-- both names render the same numbered frame lines.
SpokeIntrospect.frame_trace = SpokeIntrospect.stack_trace

local function frame_epoch_label(epoch, frames)
  local indices = {}
  for index, frame in ipairs(frames) do
    if rawequal(frame.epoch, epoch) then
      indices[#indices + 1] = tostring(index - 1)
    end
  end
  if #indices == 0 then
    return tostring(epoch)
  end
  return "(" .. table.concat(indices, ",") .. ")-" .. tostring(epoch)
end

local function walk_children(epoch, visit)
  local children = SpokeIntrospect.get_children(epoch)
  for _, child in ipairs(children) do
    visit(child)
  end
end

local function count_nodes(epoch)
  local count = 1
  walk_children(epoch, function(child)
    count = count + count_nodes(child)
  end)
  return count
end

-- Tree trace: a header, the frame trace, a second header, then a DFS dump of
-- every topmost root reachable from the frame epochs.
function SpokeIntrospect.tree_trace(frames)
  frames = frames or {}
  if #frames == 0 then
    return "(empty)"
  end

  local frame_epochs = {}
  local seen_frame_epochs = {}
  for _, frame in ipairs(frames) do
    local epoch = frame.epoch
    if epoch ~= nil and not seen_frame_epochs[epoch] then
      seen_frame_epochs[epoch] = true
      frame_epochs[#frame_epochs + 1] = epoch
    end
  end

  local roots = {}
  local seen_roots = {}
  for _, epoch in ipairs(frame_epochs) do
    local root = epoch
    while true do
      local parent = SpokeIntrospect.get_parent(root)
      if parent == nil then
        break
      end
      root = parent
    end
    if not seen_roots[root] then
      seen_roots[root] = true
      roots[#roots + 1] = root
    end
  end

  local total_nodes = 0
  for _, root in ipairs(roots) do
    total_nodes = total_nodes + count_nodes(root)
  end

  local tree_section
  if total_nodes > TREE_SIZE_THRESHOLD then
    tree_section = "(tree too large to display - " .. total_nodes .. " nodes)"
  else
    local lines = {}
    local function render(epoch, depth)
      local label = append_fault_suffix(frame_epoch_label(epoch, frames), epoch)
      lines[#lines + 1] = string.rep("    ", depth) .. "|--" .. label
      walk_children(epoch, function(child)
        render(child, depth + 1)
      end)
    end
    for _, root in ipairs(roots) do
      render(root, 0)
    end
    tree_section = table.concat(lines, "\n")
  end

  return FRAME_TRACE_HEADER
    .. "\n" .. SpokeIntrospect.stack_trace(frames)
    .. "\n" .. TREE_TRACE_HEADER
    .. "\n" .. tree_section
end

return SpokeIntrospect
