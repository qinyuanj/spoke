-- SpokeIntrospect: structural introspection for debugging reactive trees,
-- porting upstream SpokeIntrospect's TreeTrace/FrameTrace rendering. The
-- epoch hooks (_get_children / _get_parent) already exist on every epoch;
-- this module is the user-facing renderer built on them.

local SpokeIntrospect = {}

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

-- Frame trace: one line per active frame, outermost first. Accepts the
-- snapshot from SpokeRuntime.snapshot_frames().
function SpokeIntrospect.frame_trace(frames)
  local lines = {}
  for index, frame in ipairs(frames or {}) do
    lines[index] = string.format(
      "[%s] %s%s",
      frame.type or frame.kind or "None",
      tostring(frame.epoch or "<unknown>"),
      frame.phase and (" (" .. frame.phase .. ")") or "")
  end
  return table.concat(lines, "\n")
end

-- Tree trace: renders every root visible in the frame stack, with children
-- indented and each node annotated with its active frame kind.
function SpokeIntrospect.tree_trace(frames)
  frames = frames or {}
  local annotations = {}
  local seen = {}
  for _, frame in ipairs(frames) do
    local epoch = frame.epoch
    if epoch and not seen[epoch] then
      seen[epoch] = true
      annotations[epoch] = frame.type or frame.kind or "None"
    end
  end
  local roots = {}
  for epoch in pairs(seen) do
    if SpokeIntrospect.get_parent(epoch) == nil then
      roots[#roots + 1] = epoch
    end
  end
  table.sort(roots, function(a, b)
    return tostring(a) < tostring(b)
  end)

  local lines = {}
  local function render(epoch, prefix, last)
    local label = tostring(epoch)
    local annotation = annotations[epoch]
    if annotation then
      label = label .. " [" .. annotation .. "]"
    end
    lines[#lines + 1] = prefix .. label
    local children = SpokeIntrospect.get_children(epoch)
    for index, child in ipairs(children) do
      render(child, prefix .. (last and "   " or "│  "), index == #children)
    end
  end
  for index, root in ipairs(roots) do
    render(root, "", index == #roots)
  end
  return table.concat(lines, "\n")
end

return SpokeIntrospect
