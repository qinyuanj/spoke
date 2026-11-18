local LambdaEpoch = require("common.packages.spoke.runtime.lambda_epoch")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")

describe("LambdaEpoch", function()

  it("lambda_epoch_runs_init_and_tick", function()
    local init_ran = false
    local tick_ran = false

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      init_ran = true
      return function()
        tick_ran = true
      end
    end))

    assert.is_true(init_ran)
    assert.is_false(tick_ran)

    tree:flush()
    assert.is_true(tick_ran)
  end)

  it("named_constructor_sets_name", function()
    local ticked = false
    local epoch = LambdaEpoch.new("NamedLambda", function(s)
      return function()
        ticked = true
      end
    end)

    assert.are.same(epoch.name, "NamedLambda")

    local tree = SpokeTree.spawn_manual(epoch)
    tree:flush()
    assert.is_true(ticked)
  end)

  it("nil_tick_is_allowed", function()
    local init_ran = false
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      init_ran = true
      return nil
    end))

    assert.is_true(init_ran)
    assert.is_true(tree:has_pending())
    tree:flush()
    assert.is_false(tree:has_pending())
  end)

  it("lambda_epoch_can_use_builder_attachments", function()
    local log = {}
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        log[#log + 1] = "cleanup"
      end)
      s:export("key", "value")
      return function(tick_s)
        log[#log + 1] = tick_s:import("key")
      end
    end))

    tree:flush()
    assert.are.same(log, { "value" })

    tree:dispose()
    assert.are.same(log, { "value", "cleanup" })
  end)

end)
