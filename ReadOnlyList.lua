-- ReadOnlyList.lua
-- A read-only wrapper around a list

local ReadOnlyList = {}
ReadOnlyList.__index = ReadOnlyList

function ReadOnlyList.new(list)
    local self = setmetatable({}, ReadOnlyList)
    self.list = list
    return self
end

function ReadOnlyList:Count()
    return #self.list
end

function ReadOnlyList:Get(index)
    return self.list[index]
end

function ReadOnlyList:__index(key)
    if type(key) == "number" then
        return self.list[key]
    end
    return ReadOnlyList[key]
end

return ReadOnlyList
