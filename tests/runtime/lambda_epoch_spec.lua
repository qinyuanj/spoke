local LambdaEpoch = require("common.packages.spoke.runtime.lambda_epoch")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local BuilderSealing = require("tests.support.builder_sealing")

local assert_sealed = BuilderSealing.assert_sealed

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

  it("tick_builder_from_run_1_is_sealed_in_run_2_and_ports_work_outside", function()
    local builders = {}
    local observed = {}
    local owner
    local ports
    local epoch = LambdaEpoch.new(function(s)
      owner = s._owner
      ports = s:ports()
      return function(tick_s)
        builders[#builders + 1] = tick_s
        if #builders == 2 then
          local first = builders[1]
          local child = LambdaEpoch.new(function() end)
          local probe_resource_disposed = false
          local cleanup_ran = false
          local attachments_before = #owner._attachments
          assert_sealed(function() first:call(child) end)
          assert_sealed(function()
            first:use({
              dispose = function()
                probe_resource_disposed = true
              end,
            })
          end)
          assert_sealed(function()
            first:on_cleanup(function()
              cleanup_ran = true
            end)
          end)
          assert_sealed(function() first:export("late", 1) end)
          assert_sealed(function() first:ports() end)
          observed.child_unattached = child._attached == false
          observed.attachments_unchanged = #owner._attachments == attachments_before
          observed.resource_not_disposed = not probe_resource_disposed
          observed.cleanup_not_run = not cleanup_ran
        end
      end
    end)
    local tree = SpokeTree.spawn_manual(epoch)
    tree:flush()
    assert.are.same(#builders, 1)
    assert_sealed(function() builders[1]:on_cleanup(function() end) end)
    ports:request_tick()
    tree:flush()
    assert.are.same(#builders, 2)
    assert.is_true(observed.child_unattached)
    assert.is_true(observed.attachments_unchanged)
    assert.is_true(observed.resource_not_disposed)
    assert.is_true(observed.cleanup_not_run)
    assert_sealed(function() builders[2]:use(function() end) end)
    ports:request_tick()
    assert.is_true(tree:has_pending())
    tree:dispose()
  end)

  it("tick_builder_is_sealed_after_tick_error", function()
    local captured
    local epoch = LambdaEpoch.new(function()
      return function(tick_s)
        captured = tick_s
        error("lambda-tick-boom")
      end
    end)
    epoch:_attach(nil, 0, nil, nil, epoch)
    local ok, err = pcall(function() epoch:_tick() end)
    assert.is_false(ok)
    assert.is_truthy(tostring(err):find("lambda-tick-boom", 1, true))
    assert.is_not_nil(epoch.fault)
    local attachments_before = #epoch._attachments
    assert_sealed(function() captured:on_cleanup(function() end) end)
    assert_sealed(function() captured:use(function() end) end)
    assert_sealed(function() captured:call(LambdaEpoch.new(function() end)) end)
    assert_sealed(function() captured:export("k", 1) end)
    assert_sealed(function() captured:ports() end)
    assert.are.same(#epoch._attachments, attachments_before)
    epoch:detach()
  end)

end)
