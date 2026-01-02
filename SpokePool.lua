-- SpokePool.lua
-- A pool of reusable objects for avoiding GC

local SpokePool = {}
SpokePool.__index = SpokePool

function SpokePool.Create(reset)
    local self = setmetatable({}, SpokePool)
    self.pool = {}
    self.reset = reset
    self.constructor = nil
    return self
end

function SpokePool:SetConstructor(constructor)
    self.constructor = constructor
end

function SpokePool:Get()
    if #self.pool > 0 then
        return table.remove(self.pool)
    end
    if self.constructor then
        return self.constructor()
    end
    return {}  -- Default to empty table
end

function SpokePool:Return(obj)
    if self.reset then
        self.reset(obj)
    end
    table.insert(self.pool, obj)
end

return SpokePool
