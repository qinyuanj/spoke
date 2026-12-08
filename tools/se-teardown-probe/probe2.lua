-- [WF-TD2] SE teardown probe, round 2: cascade + root.
-- Round 1 showed no per-Unit Destroying at playtest stop. This round separates
-- "Destroying never fires at wholesale teardown" from "Destroying does not cascade".

local M = "[WF-TD2]"
local seq = 0

local function say(fact, text)
  print(M .. " " .. fact .. " " .. tostring(text))
end

say("BEGIN", "se-teardown-probe-round2")

local world = game:GetService("World")
if world == nil then
  say("END", "no-world")
  return
end

local function make(kind, name, parent)
  local ok, unit = pcall(function()
    return world:CreateUnit(kind, { Name = name, Parent = parent })
  end)
  if not ok or unit == nil then
    say("CREATE_FAIL", name .. " err=" .. tostring(unit))
    return nil
  end
  return unit
end

local function watch(unit, tag)
  if unit == nil then
    return false
  end
  local ok = pcall(function()
    unit.Destroying:Connect(function()
      seq = seq + 1
      local nameOk, nameVal = pcall(function() return unit.Name end)
      local parentOk, parentVal = pcall(function() return unit.Parent end)
      say("DESTROY", "seq=" .. tostring(seq) .. " tag=" .. tag
        .. " name=" .. tostring(nameVal) .. " nameOk=" .. tostring(nameOk)
        .. " parentIsNil=" .. tostring(parentVal == nil) .. " parentOk=" .. tostring(parentOk))
    end)
  end)
  if not ok then
    say("WATCH_FAIL", tag)
  end
  return ok
end

-- F3: the World root itself is a Unit. Does the root get a Destroying at teardown?
local rootWatched = watch(world, "world-root")
say("F3", "world_watched=" .. tostring(rootWatched))

-- F4: cascade. Destroying the parent while the session is alive: do the children
-- get their own Destroying, and in what order?
local cParent = make("WorldUnit", "WFTD2_CASCADE_PARENT", world)
local cA = make("WorldUnit", "WFTD2_CASCADE_CHILD_A", cParent)
local cB = make("WorldUnit", "WFTD2_CASCADE_CHILD_B", cParent)
watch(cParent, "cascade-parent")
watch(cA, "cascade-childA")
watch(cB, "cascade-childB")
say("F4", "armed=" .. tostring(cParent ~= nil) .. tostring(cA ~= nil) .. tostring(cB ~= nil))
if cParent ~= nil then
  say("F4", "destroying-parent-now")
  cParent:Destroy()
  say("F4", "parent-destroy-returned")
end

-- F5: a unit that came from the map. Destroy it on purpose to confirm scene units
-- take a Destroying connection at all (round 1 could not tell a bad connection from
-- a silent teardown).
local okChildren, children = pcall(function() return world:GetChildren() end)
if okChildren and children ~= nil then
  local picked = nil
  for _, u in ipairs(children) do
    if u ~= nil and u ~= world and u.Name ~= nil and u ~= cParent then
      picked = u
      break
    end
  end
  if picked ~= nil then
    local okName, sceneName = pcall(function() return picked.Name end)
    watch(picked, "scene")
    say("F5", "scene_pick=" .. tostring(sceneName) .. " ok=" .. tostring(okName) .. " destroying-now")
    pcall(function() picked:Destroy() end)
    say("F5", "scene-destroy-returned")
  else
    say("F5", "no-scene-candidate")
  end
  say("SCENE", "worldChildren=" .. tostring(#children))
else
  say("SCENE", "children_unreadable")
end

-- Left alive on purpose: these are the units the stopping playtest must tear down.
local keep1 = make("WorldUnit", "WFTD2_KEEP_1", world)
local keep2 = make("WorldUnit", "WFTD2_KEEP_2", keep1)
watch(keep1, "keep1")
watch(keep2, "keep2")
say("ARMED_KEEP", tostring(keep1 ~= nil) .. tostring(keep2 ~= nil))
say("END", "armed")
