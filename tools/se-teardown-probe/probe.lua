-- [WF-TD] SE teardown probe: does every live Unit get its own Destroying at 关局?
-- Inject into the playtest runtime, NOT the editor:
--   editor-cli exec --platform server --file tools/se-teardown-probe/probe.lua --json
--   editor-cli exec --platform client --file tools/se-teardown-probe/probe.lua --json
-- Every line carries the [WF-TD] marker so one log grep collects the whole run.

local M = "[WF-TD]"

local function say(fact, text)
  print(M .. " " .. fact .. " " .. tostring(text))
end

say("BEGIN", "se-teardown-probe")

local world = game:GetService("World")
say("REALM", "world=" .. tostring(world ~= nil))
if world == nil then
  say("END", "no-world")
  return
end

-- The control unit is destroyed while the session is alive. Without that positive
-- control, "no DESTROY lines after teardown" cannot be told apart from broken
-- instrumentation.
local function make(kind, name, parent)
  local ok, unit = pcall(function()
    return world:CreateUnit(kind, { Name = name, Parent = parent })
  end)
  if not ok then
    say("CREATE_FAIL", name .. " err=" .. tostring(unit))
    return nil
  end
  if unit == nil then
    say("CREATE_NIL", name)
  end
  return unit
end

local armed = 0

local function watch(unit, tag)
  if unit == nil then
    return
  end
  local ok = pcall(function()
    unit.Destroying:Connect(function()
      local nameOk, nameVal = pcall(function() return unit.Name end)
      local parentOk, parentVal = pcall(function() return unit.Parent end)
      local parentNameOk, parentNameVal = pcall(function()
        local p = unit.Parent
        if p == nil then return "<nil>" end
        return p.Name
      end)
      local ancOk, ancVal = pcall(function() return unit:IsDescendantOf(world) end)
      say("DESTROY", tag
        .. " name=" .. tostring(nameVal) .. " nameOk=" .. tostring(nameOk)
        .. " parentIsNil=" .. tostring(parentVal == nil) .. " parentOk=" .. tostring(parentOk)
        .. " parentName=" .. tostring(parentNameVal) .. " parentNameOk=" .. tostring(parentNameOk)
        .. " descendantOfWorld=" .. tostring(ancVal) .. " ancOk=" .. tostring(ancOk))
    end)
  end)
  if ok then
    armed = armed + 1
  else
    say("WATCH_FAIL", tag)
  end
end

-- Three units kept alive to the end of the round, one of them a parent/child group.
local parentUnit = make("WorldUnit", "WFTD_PARENT", world)
local childA = make("WorldUnit", "WFTD_CHILD_A", parentUnit)
local childB = make("WorldUnit", "WFTD_CHILD_B", parentUnit)
local loneUnit = make("WorldUnit", "WFTD_LONE", world)

watch(parentUnit, "parent")
watch(childA, "childA")
watch(childB, "childB")
watch(loneUnit, "lone")

-- Positive control: fires immediately, while the session is still running.
local controlUnit = make("WorldUnit", "WFTD_CONTROL", world)
watch(controlUnit, "control")
if controlUnit ~= nil then
  controlUnit:Destroy()
  say("CONTROL", "destroyed")
end

-- Units that came from the map rather than from this script: do they get it too?
local okChildren, children = pcall(function() return world:GetChildren() end)
if okChildren and children ~= nil then
  local watched = 0
  for _, u in ipairs(children) do
    if watched < 2 and u ~= parentUnit and u ~= loneUnit and u ~= controlUnit then
      watch(u, "scene")
      watched = watched + 1
    end
  end
  say("SCENE", "worldChildren=" .. tostring(#children) .. " watched=" .. tostring(watched))
else
  say("SCENE", "children_unreadable")
end

say("ARMED", "count=" .. tostring(armed))
