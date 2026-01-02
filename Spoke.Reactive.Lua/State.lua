-- State.lua
-- A read-write reactive value with event subscriptions

local Trigger = require("Trigger")

local State = {}
State.__index = State

function State.Create(val)
    return State.new(val)
end

function State.new(value)
    local self = setmetatable({}, State)
    self.value = value
    self.trigger = Trigger.Create()
    return self
end

function State:Now()
    return self.value
end

function State:Subscribe(action)
    return self.trigger:Subscribe(action)
end

function State:Unsubscribe(action)
    self.trigger:Unsubscribe(action)
end

function State:Set(value)
    if self.value == value then
        return
    end
    self.value = value
    self.trigger:Invoke(value)
end

function State:Update(setter)
    if not setter then
        return
    end
    self:Set(setter(self:Now()))
end

return State
