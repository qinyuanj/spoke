-- LambdaEpoch.lua
-- Define epochs in a functional composition style

local LambdaEpoch = {}
LambdaEpoch.__index = LambdaEpoch

function LambdaEpoch.new(name, block)
    local Epoch = require("Epoch")
    local self = setmetatable({}, LambdaEpoch)
    setmetatable(LambdaEpoch, {__index = Epoch})
    
    self.Name = name or "LambdaEpoch"
    self.block = block
    
    -- Initialize base Epoch
    Epoch.init(self)
    
    return self
end

function LambdaEpoch:Init(s)
    return self.block(s)
end

return LambdaEpoch
