local Heap = require("common.packages.spoke.runtime.heap")

describe("Heap", function()

  it("values_are_removed_in_comparator_order", function()
    local heap = Heap.new(function(a, b)
      return a.priority - b.priority
    end)

    heap:insert({ priority = 3, name = "third" })
    heap:insert({ priority = 1, name = "first" })
    heap:insert({ priority = 2, name = "second" })

    assert.are.same(heap:count(), 3)
    assert.are.same(heap:peek_min().name, "first")
    assert.are.same(heap:count(), 3)
    assert.are.same(heap:remove_min().name, "first")
    assert.are.same(heap:remove_min().name, "second")
    assert.are.same(heap:remove_min().name, "third")
    assert.are.same(heap:count(), 0)
  end)

  it("stress_random_inserts_remove_min_is_sorted", function()
    local heap = Heap.new(function(a, b)
      return a - b
    end)
    local seed = 1337
    local total = 500
    for _ = 1, total do
      seed = (seed * 1103515245 + 12345) & 0x7fffffff
      heap:insert(seed % 10000)
    end
    assert.are.same(heap:count(), total)
    local previous = -1
    for _ = 1, total do
      local current = heap:remove_min()
      assert.is_true(current >= previous)
      previous = current
    end
    assert.are.same(heap:count(), 0)
  end)

  it("empty_operations_raise", function()
    local heap = Heap.new(function(a, b)
      return a - b
    end)

    assert.has_error(function()
      heap:peek_min()
    end)
    assert.has_error(function()
      heap:remove_min()
    end)
  end)

end)
