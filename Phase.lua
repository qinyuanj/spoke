-- Phase.lua
-- A specialized Effect which only runs its block when mountWhen is true

local BaseEffect = require("Spoke.BaseEffect").BaseEffect

local Phase = {}
Phase.__index = Phase
setmetatable(Phase, {__index = BaseEffect})

function Phase.new(name, mountWhen, block, triggers)
    local self = BaseEffect.new(name, triggers or {})
    setmetatable(self, Phase)
    
    self.mountWhen = mountWhen
    self.block = function(s)
        if mountWhen:Now() then
            if block then
                block(s)
            end
        end
    end
    
    return self
end

function Phase:Init(builder)
    local mountBlock = BaseEffect.Init(self, builder)
    self:AddStaticTrigger(self.mountWhen)
    return mountBlock
end

return Phase
