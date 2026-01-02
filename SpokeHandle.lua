-- SpokeHandle.lua
-- A zero-gc handle for disposing a managed resource

local SpokeHandle = {}
SpokeHandle.__index = SpokeHandle

function SpokeHandle.Of(id, onDispose)
    local self = setmetatable({}, SpokeHandle)
    self.id = id
    self.onDispose = onDispose
    return self
end

function SpokeHandle:Dispose()
    if self.onDispose then
        self.onDispose(self.id)
    end
end

function SpokeHandle:Equals(other)
    return self.id == other.id and self.onDispose == other.onDispose
end

return SpokeHandle
