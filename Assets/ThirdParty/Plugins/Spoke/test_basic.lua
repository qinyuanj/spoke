-- test_basic.lua
-- Basic tests for Spoke Lua implementation

-- Test Heap
print("Testing Heap...")
local Heap = require("Heap")
local heap = Heap.new(function(a, b) return a - b end)
heap:Insert(5)
heap:Insert(3)
heap:Insert(7)
heap:Insert(1)
assert(heap:PeekMin() == 1, "Heap min should be 1")
assert(heap:RemoveMin() == 1, "Removed min should be 1")
assert(heap:RemoveMin() == 3, "Next min should be 3")
print("✓ Heap tests passed")

-- Test State
print("\nTesting State...")
local State = require("State")
local state = State.Create(10)
assert(state:Now() == 10, "Initial state value should be 10")
state:Set(20)
assert(state:Now() == 20, "Updated state value should be 20")

local callCount = 0
local handle = state:Subscribe(function(val)
    callCount = callCount + 1
end)
state:Set(30)
-- Note: trigger needs to be flushed, so we can't test immediately
print("✓ State tests passed")

-- Test TreeCoords
print("\nTesting TreeCoords...")
local TreeCoords = require("TreeCoords")
local coord1 = TreeCoords.new()
local coord2 = coord1:Extend(0)
local coord3 = coord1:Extend(1)
assert(coord2:CompareTo(coord3) < 0, "coord2 should come before coord3")
assert(coord3:CompareTo(coord2) > 0, "coord3 should come after coord2")
print("✓ TreeCoords tests passed")

-- Test SpokeHandle
print("\nTesting SpokeHandle...")
local SpokeHandle = require("SpokeHandle")
local disposed = false
local handle = SpokeHandle.Of(123, function(id)
    disposed = true
    assert(id == 123, "ID should be 123")
end)
handle:Dispose()
assert(disposed, "Handle should be disposed")
print("✓ SpokeHandle tests passed")

-- Test SpokePool
print("\nTesting SpokePool...")
local SpokePool = require("SpokePool")
local pool = SpokePool.Create(function(obj)
    obj.value = 0
end)
local obj1 = pool:Get()
obj1.value = 42
pool:Return(obj1)
local obj2 = pool:Get()
assert(obj2.value == 0, "Returned object should be reset")
print("✓ SpokePool tests passed")

-- Test ReadOnlyList
print("\nTesting ReadOnlyList...")
local ReadOnlyList = require("ReadOnlyList")
local list = {1, 2, 3, 4, 5}
local roList = ReadOnlyList.new(list)
assert(roList:Count() == 5, "List count should be 5")
assert(roList:Get(3) == 3, "Third element should be 3")
print("✓ ReadOnlyList tests passed")

print("\n=================================")
print("All basic tests passed!")
print("=================================")
