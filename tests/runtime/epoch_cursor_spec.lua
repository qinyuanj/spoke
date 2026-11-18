local EpochCursor = require("common.packages.spoke.runtime.epoch_cursor")

-- Build a minimal fake epoch tree: only the fields EpochCursor reads.
local function make_epoch(name, parent, coord_index, depth, tick_index)
  local epoch = {
    name = name,
    _parent = parent,
    _coord_index = coord_index,
    _depth = depth,
    _tick_index = tick_index,
  }
  return epoch
end

describe("EpochCursor", function()

  it("compare_orders_siblings_by_coord_index", function()
    local root = make_epoch("root", nil, 0, 0, -1)
    local a = make_epoch("a", root, 0, 1, -1)
    local b = make_epoch("b", root, 1, 1, -1)

    assert.are.same(EpochCursor.compare(a, a), 0)
    assert.is_true(EpochCursor.compare(a, b) < 0)
    assert.is_true(EpochCursor.compare(b, a) > 0)
  end)

  it("compare_orders_ancestor_before_descendant", function()
    local root = make_epoch("root", nil, 0, 0, -1)
    local child = make_epoch("child", root, 0, 1, -1)
    local grandchild = make_epoch("grandchild", child, 0, 2, -1)

    assert.is_true(EpochCursor.compare(root, child) < 0)
    assert.is_true(EpochCursor.compare(child, grandchild) < 0)
  end)

  it("compare_falls_back_for_deep_divergence", function()
    -- Depth 17 forces packed coords invalid, so EpochCursor.compare walks parents.
    local root = make_epoch("root", nil, 0, 0, -1)
    local function chain(side)
      local parent = root
      local leaf
      for depth = 1, 17 do
        leaf = make_epoch(side .. "-" .. depth, parent, side == "left" and 0 or 1, depth, -1)
        parent = leaf
      end
      return leaf
    end

    local left_leaf = chain("left")
    local right_leaf = chain("right")

    assert.is_true(EpochCursor.compare(left_leaf, right_leaf) < 0)
    assert.is_true(EpochCursor.compare(right_leaf, left_leaf) > 0)
  end)

  it("compare_works_without_global_rawequal", function()
    local saved_rawequal = rawequal
    _G.rawequal = nil
    package.loaded["common.packages.spoke.runtime.epoch_cursor"] = nil

    local ok, err = pcall(function()
      local EpochCursorNoRaw = require("common.packages.spoke.runtime.epoch_cursor")
      local root = make_epoch("root", nil, 0, 0, -1)
      local a = make_epoch("a", root, 0, 1, -1)
      local b = make_epoch("b", root, 1, 1, -1)

      assert.are.same(EpochCursorNoRaw.compare(a, a), 0)
      assert.is_true(EpochCursorNoRaw.compare(a, b) < 0)
      assert.is_true(EpochCursorNoRaw.compare(b, a) > 0)
    end)

    _G.rawequal = saved_rawequal
    package.loaded["common.packages.spoke.runtime.epoch_cursor"] = nil

    assert.is_true(ok, err)
  end)

  it("resolve_coords_builds_root_for_orphan", function()
    local root = make_epoch("root", nil, 0, 0, -1)
    local coords = EpochCursor.resolve_coords(root)
    assert.is_true(coords:is_valid())
    assert.are.same(coords.depth, 0)
  end)

end)
