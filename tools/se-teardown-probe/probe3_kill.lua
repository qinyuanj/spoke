-- [WF-TD3] Second chunk: destroy the Unit the first chunk armed.
local M = "[WF-TD3]"
local world = game:GetService("World")
local target = world and world:FindFirstChild("WFTD3_LATE")
if target == nil then
  print(M .. " KILL target-missing")
  return
end
print(M .. " KILL found name=" .. tostring(target.Name))
target:Destroy()
print(M .. " KILL returned")
