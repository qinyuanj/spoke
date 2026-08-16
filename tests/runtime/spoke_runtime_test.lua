local lu = require("luaunit")
local Epoch = require("src.spoke.runtime.epoch")
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local State = require("src.spoke.reactive.state")

TestSpokeRuntime = {}

-- #39: port of SpokeRuntimeTests.Batch_NestedHolds_Stack — nested batches
-- stack their holds; only the outermost release flushes.
function TestSpokeRuntime.test_nested_batches_hold_until_outermost_releases()
  local ports
  local ticks = 0
  local Root = Epoch.extend("Root", {
    init = function(_, s)
      ports = s:ports()
      return function()
        ticks = ticks + 1
      end
    end,
  })

  local tree = SpokeTree.spawn(Root.new())
  lu.assertEquals(ticks, 1)

  SpokeRuntime.batch(function()
    ports:request_tick()
    lu.assertEquals(ticks, 1, "outer hold defers")

    SpokeRuntime.batch(function()
      ports:request_tick()
      lu.assertEquals(ticks, 1, "inner hold defers")
    end)
    lu.assertEquals(ticks, 1, "inner release does not flush under outer hold")

    SpokeRuntime.batch(function()
      ports:request_tick()
      lu.assertEquals(ticks, 1, "sibling inner hold defers again")
    end)
    lu.assertEquals(ticks, 1)
  end)

  lu.assertEquals(ticks, 2, "outermost release flushes exactly once")

  tree:dispose()
end

-- #39: port of SpokeRuntimeTests.AutoTrees_OrderedByCreation_WhenSameFlushLayer
-- — auto trees spawned in one batch flush in creation order.
function TestSpokeRuntime.test_auto_trees_flush_in_creation_order_within_batch()
  local log = {}
  local function make(label)
    local Root = Epoch.extend("Root" .. label, {
      init = function()
        return function()
          log[#log + 1] = label
        end
      end,
    })
    return SpokeTree.spawn(Root.new())
  end

  local a, b
  SpokeRuntime.batch(function()
    a = make("A")
    b = make("B")
  end)

  lu.assertEquals(log, { "A", "B" })

  a:dispose()
  b:dispose()
end

-- #39: port of SpokeRuntimeTests.SpawnEager_OutranksSpawn_WhenSameBatch —
-- the eager tree (flush layer -1) flushes before the default tree (layer 0).
function TestSpokeRuntime.test_eager_tree_flushes_before_normal_tree_in_same_batch()
  local log = {}
  local function make(label)
    local Root = Epoch.extend("Root" .. label, {
      init = function()
        return function()
          log[#log + 1] = label
        end
      end,
    })
    return Root.new()
  end

  local eager, normal
  SpokeRuntime.batch(function()
    eager = SpokeTree.spawn_eager(make("E"))
    normal = SpokeTree.spawn(make("N"))
  end)

  lu.assertEquals(log, { "E", "N" })

  eager:dispose()
  normal:dispose()
end

-- #39: port of SpokeRuntimeTests.SpawnEager_EnablesWriteThenRead_ViaNestedFlush
-- — a default tree spawned after an eager tree in the same batch observes the
-- value the eager tree wrote during its own flush.
function TestSpokeRuntime.test_eager_write_visible_to_later_normal_tree()
  local shared = State.new(0)
  local read_log = {}
  local EagerRoot = Epoch.extend("EagerRoot", {
    init = function()
      return function()
        shared:set(42)
      end
    end,
  })
  local NormalRoot = Epoch.extend("NormalRoot", {
    init = function()
      return function()
        read_log[#read_log + 1] = shared:now()
      end
    end,
  })

  local eager, normal
  SpokeRuntime.batch(function()
    eager = SpokeTree.spawn_eager(EagerRoot.new())
    normal = SpokeTree.spawn(NormalRoot.new())
  end)

  lu.assertEquals(read_log, { 42 },
    "normal tree reads the value the eager tree wrote in the same batch")

  eager:dispose()
  normal:dispose()
end

-- #39: port of SpokeRuntimeTests.CompareTo_OrdersBySpawnOrder_WhileSpawnedTreeIsBoosted
-- — a tree spawned mid-pass at the current flush layer is boosted into the
-- same pass, and the boost expires (with a heap rebuild) once its bootstrap
-- frame pops, restoring layer ordering.
function TestSpokeRuntime.test_boosted_tree_flushes_in_same_pass_and_boost_expires()
  local log = {}
  local B
  local RootB = Epoch.extend("RootB", {
    init = function()
      return function()
        log[#log + 1] = "B"
      end
    end,
  })
  local RootA = Epoch.extend("RootA", {
    init = function()
      return function()
        log[#log + 1] = "A"
        B = SpokeTree.new("B", RootB.new(), "Auto", 0)
      end
    end,
  })

  local A = SpokeTree.new("A", RootA.new(), "Auto", 0)
  -- A's initial flush ticks RootA, which spawns B at the same layer while
  -- the pass is active: B is boosted and joins the same pass.
  lu.assertEquals(log, { "A", "B" })
  lu.assertNil(SpokeRuntime._boosted_trees[B], "boost expired after bootstrap")
  lu.assertNil(SpokeRuntime._boosted_trees[A])

  A:dispose()
  B:dispose()
end
