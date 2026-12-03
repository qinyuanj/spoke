-- Facade test: require("common.packages.spoke.api") aggregates the 13 public classes
-- plus the batch function, identical to the deep requires; internals stay out.

describe("Init", function()

local PUBLIC_TABLES = {
  "Epoch", "Ticker", "SpokeTree", "Dock", "LambdaEpoch", "SpokeHandle",
  "Trigger", "State", "Effect", "Reaction", "Memo", "Phase", "EffectBuilder",
}
local PUBLIC_FUNCTIONS = {
  "batch",
}

  it("facade_exposes_exactly_the_public_surface", function()
    local spoke = require("common.packages.spoke.api")
    assert.are.same(type(spoke), "table")

    for _, name in ipairs(PUBLIC_TABLES) do
      assert.are.same(type(spoke[name]), "table", name .. " missing from facade")
    end
    for _, name in ipairs(PUBLIC_FUNCTIONS) do
      assert.are.same(type(spoke[name]), "function", name .. " missing from facade")
    end

    local public_set = {}
    for _, name in ipairs(PUBLIC_TABLES) do
      public_set[name] = true
    end
    for _, name in ipairs(PUBLIC_FUNCTIONS) do
      public_set[name] = true
    end
    local count = 0
    for key, _ in pairs(spoke) do
      count = count + 1
      assert.is_true(public_set[key] == true, "unexpected export: " .. tostring(key))
    end
    assert.are.same(count, #PUBLIC_TABLES + #PUBLIC_FUNCTIONS)
    assert.are.same(count, 14)

    -- Internal types are not promoted into the facade (#2: 保持内部).
    assert.is_nil(spoke.SpokeRuntime)
    assert.is_nil(spoke.Heap)
    assert.is_nil(spoke.PackedTreeCoords)
    assert.is_nil(spoke.SpokeException)
  end)

  it("facade_entries_are_the_deep_require_classes", function()
    local spoke = require("common.packages.spoke.api")
    assert.are.equal(spoke.Epoch, require("common.packages.spoke.runtime.epoch"))
    assert.are.equal(spoke.Ticker, require("common.packages.spoke.runtime.ticker"))
    assert.are.equal(spoke.SpokeTree, require("common.packages.spoke.runtime.spoke_tree"))
    assert.are.equal(spoke.Dock, require("common.packages.spoke.runtime.dock"))
    assert.are.equal(spoke.LambdaEpoch, require("common.packages.spoke.runtime.lambda_epoch"))
    assert.are.equal(spoke.SpokeHandle, require("common.packages.spoke.runtime.spoke_handle"))
    assert.are.equal(spoke.Trigger, require("common.packages.spoke.reactive.trigger"))
    assert.are.equal(spoke.State, require("common.packages.spoke.reactive.state"))
    assert.are.equal(spoke.Effect, require("common.packages.spoke.reactive.effect"))
    assert.are.equal(spoke.Reaction, require("common.packages.spoke.reactive.reaction"))
    assert.are.equal(spoke.Memo, require("common.packages.spoke.reactive.memo"))
    assert.are.equal(spoke.Phase, require("common.packages.spoke.reactive.phase"))
    assert.are.equal(spoke.EffectBuilder, require("common.packages.spoke.reactive.effect_builder"))
    assert.are.equal(spoke.batch, require("common.packages.spoke.runtime.spoke_runtime").batch)
  end)

  it("facade_smoke_tree_and_reactive", function()
    local spoke = require("common.packages.spoke.api")

    -- Runtime smoke: a LambdaEpoch tree ticks and flushes.
    local ticks = 0
    local tree = spoke.SpokeTree.spawn_manual(spoke.LambdaEpoch.new("root", function(_)
      return function()
        ticks = ticks + 1
      end
    end))
    tree:tick()
    tree:flush()
    assert.are.same(ticks, 1)
    tree:dispose()

    -- Reactive smoke: State notifies subscribers through the facade classes.
    local seen
    local state = spoke.State.new(1)
    state:subscribe(function(v) seen = v end)
    state:set(2)
    assert.are.same(seen, 2)
    assert.are.same(state:now(), 2)
  end)

end)
