-- [WF-TD3] Arm one Unit from one injected chunk; a later, separate chunk destroys it.
-- Purpose: prove a Destroying connection registered by an injected script survives the
-- end of that script. Without this, "no events at teardown" cannot be told apart from
-- "the injection's connections die when the chunk returns".
local M = "[WF-TD3]"
local world = game:GetService("World")
if world == nil then
  print(M .. " ARM no-world")
  return
end
local ok, unit = pcall(function()
  return world:CreateUnit("WorldUnit", { Name = "WFTD3_LATE", Parent = world })
end)
if not ok or unit == nil then
  print(M .. " ARM create-fail " .. tostring(unit))
  return
end
unit.Destroying:Connect(function()
  local nameOk, nameVal = pcall(function() return unit.Name end)
  print(M .. " DESTROY-ACROSS-CHUNKS name=" .. tostring(nameVal) .. " nameOk=" .. tostring(nameOk))
end)
print(M .. " ARM ok name=WFTD3_LATE")
