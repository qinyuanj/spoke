-- SpokeHandle.lua
-- A zero-gc handle for disposing a managed resource

local SpokeHandle = {}
SpokeHandle.__index = SpokeHandle

function SpokeHandle.Of(id, onDispose)
    if onDispose ~= nil and type(onDispose) ~= "function" then
        error("onDispose must be a function or nil, got " .. type(onDispose))
    end
    local self = setmetatable({}, SpokeHandle)
    self.id = id
    self.onDispose = onDispose
    return self
end

function SpokeHandle:Dispose()
    if self.onDispose then
        local success, err = pcall(function()
            self.onDispose(self.id)
        end)
        if not success then
            print("Warning: Handle disposal failed: " .. tostring(err))
        end
    end
    -- Clear the handler to prevent double disposal
    self.onDispose = nil
end

function SpokeHandle:Equals(other)
    if other == nil then
        return false
    end
    if not other.id or not other.onDispose then
        return false
    end
    return self.id == other.id and self.onDispose == other.onDispose
end

return SpokeHandle
