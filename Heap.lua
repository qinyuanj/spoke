-- Heap.lua
-- A min-heap data structure for priority queue operations

local Heap = {}
Heap.__index = Heap

function Heap.new(comparison)
    local self = setmetatable({}, Heap)
    self.heap = {}
    self.comparison = comparison
    return self
end

function Heap:Count()
    return #self.heap
end

function Heap:Insert(value)
    table.insert(self.heap, value)
    self:HeapifyUp(#self.heap)
end

function Heap:RemoveMin()
    if #self.heap == 0 then
        error("Heap is empty")
    end
    local min = self.heap[1]
    self:RemoveAt(1)
    return min
end

function Heap:PeekMin()
    if #self.heap == 0 then
        error("Heap is empty")
    end
    return self.heap[1]
end

function Heap:RemoveAt(index)
    local lastIndex = #self.heap
    if index ~= lastIndex then
        self:Swap(index, lastIndex)
    end
    table.remove(self.heap, lastIndex)
    if index <= #self.heap then
        self:HeapifyDown(index)
    end
end

function Heap:HeapifyUp(index)
    local item = self.heap[index]
    local parent = math.floor((index - 1) / 2) + 1  -- Lua is 1-indexed
    while index > 1 and self.comparison(item, self.heap[parent]) < 0 do
        self.heap[index] = self.heap[parent]
        index = parent
        parent = math.floor((index - 1) / 2) + 1
    end
    self.heap[index] = item
end

function Heap:HeapifyDown(index)
    while true do
        local leftChild = 2 * index
        local rightChild = 2 * index + 1
        local smallest = index
        
        if leftChild <= #self.heap and self.comparison(self.heap[leftChild], self.heap[smallest]) < 0 then
            smallest = leftChild
        end
        if rightChild <= #self.heap and self.comparison(self.heap[rightChild], self.heap[smallest]) < 0 then
            smallest = rightChild
        end
        if smallest == index then
            break
        end
        self:Swap(index, smallest)
        index = smallest
    end
end

function Heap:Swap(i, j)
    local tmp = self.heap[i]
    self.heap[i] = self.heap[j]
    self.heap[j] = tmp
end

return Heap
