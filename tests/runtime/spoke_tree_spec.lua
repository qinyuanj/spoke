local Epoch = require("common.packages.spoke.runtime.epoch")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeException = require("common.packages.spoke.runtime.spoke_exception")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")

describe("SpokeTree", function()

  it("manual_tick_steps_once_and_flush_drains", function()
    local ports
    local ticks = 0
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        ports = s:ports()
        return function()
          ticks = ticks + 1
          if ticks < 3 then
            ports:request_tick()
          end
        end
      end,
    })

    local tree = SpokeTree.spawn_manual(Root.new())
    tree:tick()
    assert.are.same(ticks, 1)
    assert.is_true(tree:has_pending())

    tree:flush()
    assert.are.same(ticks, 3)
    assert.is_false(tree:has_pending())
  end)

  it("auto_tree_flushes_inline_and_batch_defers_until_release", function()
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
    assert.are.same(ticks, 1)

    SpokeRuntime.batch(function()
      ports:request_tick()
      assert.are.same(ticks, 1)
    end)
    assert.are.same(ticks, 2)
    assert.is_false(tree:has_pending())
  end)

  it("auto_fault_is_recorded_without_escaping_to_host", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return function()
          error("tick-boom")
        end
      end,
    })

    local tree = SpokeTree.spawn(Root.new())
    assert.is_true(SpokeException.is(tree.fault))
    assert.is_truthy((tree.fault.cause):find("tick-boom", 1, true))
  end)

  it("runtime_frame_is_visible_during_tick_and_captured_on_fault", function()
    local observed_type
    local Root = Epoch.extend("Root", {
      init = function()
        return function()
          observed_type = SpokeRuntime.frames[#SpokeRuntime.frames].type
          error("frame-boom")
        end
      end,
    })

    local tree = SpokeTree.spawn(Root.new())
    assert.are.same(observed_type, "Tick")
    assert.are.same(tree.fault.stack_snapshot[#tree.fault.stack_snapshot].type, "Tick")
    local bootstrap_seen = false
    for _, frame in ipairs(tree.fault.stack_snapshot) do
      if frame.type == "Bootstrap" then
        bootstrap_seen = true
      end
    end
    assert.is_true(bootstrap_seen)
  end)

  it("manual_drive_rejects_reentrancy", function()
    local tree
    local Root = Epoch.extend("Root", {
      init = function()
        return function()
          assert.has_error(function()
            tree:flush()
          end)
        end
      end,
    })

    tree = SpokeTree.spawn_manual(Root.new())
    tree:tick()
  end)

  it("auto_and_manual_drive_methods_are_separate", function()
    local auto = SpokeTree.spawn(Epoch.new())
    assert.has_error(function()
      auto:flush()
    end)
    assert.has_error(function()
      auto:tick()
    end)

    local manual = SpokeTree.spawn_manual(Epoch.new())
    assert.is_nil(manual.fault)
  end)

  it("tree_guard_stops_a_ping_ponging_manual_tree", function()
    local first_ports
    local second_ports
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:call(Epoch.extend("First", {
          init = function(_, child_s)
            first_ports = child_s:ports()
            return function()
              second_ports:request_tick()
            end
          end,
        }).new())
        s:call(Epoch.extend("Second", {
          init = function(_, child_s)
            second_ports = child_s:ports()
            return function()
              first_ports:request_tick()
            end
          end,
        }).new())
      end,
    })

    local tree = SpokeTree.spawn_manual(Root.new())
    tree:flush()

    assert.is_not_nil(tree.fault)
    assert.is_false(tree:has_pending())
  end)

  it("tree_guard_faults_when_an_epoch_retriggers_itself", function()
    local ports
    local ticks = 0
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        ports = s:ports()
        return function()
          ticks = ticks + 1
          if ticks < 5000 then
            ports:request_tick()
          end
        end
      end,
    })
    local tree = SpokeTree.spawn_manual(Root.new(), {
      logger = { error = function() end },
    })

    tree:flush()

    assert.is_true(SpokeException.is(tree.fault))
    assert.is_truthy(tostring(tree.fault.cause):find("Exceed oscillation limit", 1, true))
    assert.is_false(tree:has_pending())
    assert.is_true(ticks < 5000)
    tree:dispose()
  end)

  it("tree_guard_starts_over_when_the_host_ticks_manually", function()
    local ports
    local ticks = 0
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        ports = s:ports()
        return function()
          ticks = ticks + 1
          ports:request_tick()
        end
      end,
    })
    local tree = SpokeTree.spawn_manual(Root.new())

    for _ = 1, 3000 do
      tree:tick()
    end

    assert.is_nil(tree.fault)
    assert.are.same(ticks, 3000)
    tree:dispose()
  end)

  it("flush_can_process_more_than_1000_ordinary_epochs", function()
    local ticks = 0
    local Child = Epoch.extend("Child", {
      init = function()
        return function()
          ticks = ticks + 1
        end
      end,
    })
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        for _ = 1, 1001 do
          s:call(Child.new())
        end
      end,
    })

    local tree = SpokeTree.spawn_manual(Root.new())
    tree:flush()

    assert.are.same(ticks, 1001)
    assert.is_nil(tree.fault)
  end)

  it("nested_auto_tree_flushes_inside_creator_frame", function()
    local log = {}
    local inner
    local outer = SpokeTree.spawn(Epoch.extend("Outer", {
      init = function()
        return function()
          log[#log + 1] = "before"
          inner = SpokeTree.spawn(Epoch.extend("Inner", {
            init = function()
              return function()
                log[#log + 1] = "inner"
              end
            end,
          }).new())
          log[#log + 1] = "after"
        end
      end,
    }).new())

    assert.are.same(log, { "before", "inner", "after" })
    assert.is_nil(outer.fault)
    assert.is_nil(inner.fault)
  end)

  it("runtime_guard_stops_cross_tree_ping_pong", function()
    local first_ports
    local second_ports
    local armed = false
    local messages = {}
    local first_ticks = 0
    local previous_log = SpokeError.log
    SpokeError.log = function(message)
      messages[#messages + 1] = tostring(message)
    end

    local first = SpokeTree.spawn(Epoch.extend("FirstTree", {
      init = function(_, s)
        first_ports = s:ports()
        return function()
          first_ticks = first_ticks + 1
          if armed then
            second_ports:request_tick()
          end
        end
      end,
    }).new())
    local second = SpokeTree.spawn(Epoch.extend("SecondTree", {
      init = function(_, s)
        second_ports = s:ports()
        return function()
          if armed then
            first_ports:request_tick()
          end
        end
      end,
    }).new())
    armed = true
    first_ports:request_tick()
    SpokeError.log = previous_log

    assert.is_not_nil(first)
    assert.is_not_nil(second)
    assert.is_true(table.concat(messages, "\n"):find("oscillation limit", 1, true) ~= nil)

    armed = false
    local before_rearm = first_ticks
    first_ports:request_tick()
    assert.are.same(first_ticks, before_rearm + 1)
  end)

  it("dispose_during_tick_is_deferred_until_tick_returns", function()
    local log = {}
    local frames_during_cleanup
    local tree
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:on_cleanup(function()
          log[#log + 1] = "cleanup"
          frames_during_cleanup = #SpokeRuntime.frames
        end)
        return function()
          log[#log + 1] = "before"
          tree:dispose()
          log[#log + 1] = "after"
        end
      end,
    })

    tree = SpokeTree.spawn_manual(Root.new())
    tree:flush()
    assert.are.same(log, { "before", "after", "cleanup" })
    assert.are.same(frames_during_cleanup, 0)
  end)


-- #31: a root tree's _request_tick must route to the runtime scheduler, not
-- fall back to inserting the tree into its own pending heap (which would tick
-- the tree itself as if it were a plain epoch).
  it("tree_request_tick_routes_to_runtime_not_own_heap", function()
    local ticks = 0
    local Root = Epoch.extend("Root", {
      init = function()
        return function()
          ticks = ticks + 1
        end
      end,
    })

    local tree = SpokeTree.spawn(Root.new())
    assert.are.same(ticks, 1)

    SpokeRuntime.batch(function()
      tree:_request_tick()
      -- Queued on the runtime scheduler (try_flush is held by the batch),
      -- while the tree's own pending heap stays empty.
      assert.is_true(tree._runtime_pending)
      assert.are.same(SpokeRuntime._scheduled_trees:count(), 1)
      assert.are.same(tree._pending:count(), 0)
    end)

    tree:dispose()
  end)

-- #31: manual trees are driven explicitly; a self-tick request is a no-op.
  it("manual_tree_request_tick_is_inert", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return function() end
      end,
    })

    local tree = SpokeTree.spawn_manual(Root.new())
    assert.are.same(tree._pending:count(), 1)

    tree:_request_tick()

    assert.is_false(tree._runtime_pending)
    assert.are.same(tree._pending:count(), 1)

    tree:dispose()
  end)

  it("new_without_a_name_defaults_the_name_and_flush_mode", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return nil
      end,
    })

    local tree = SpokeTree.new(Root.new())

    assert.are.same(tostring(tree), "SpokeTree")
    assert.are.same(tree.flush_mode, "Auto")
    assert.are.same(tree.flush_layer, 0)

    tree:dispose()
  end)

  it("new_takes_a_leading_name_with_mode_and_layer", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return nil
      end,
    })

    local tree = SpokeTree.new("Named", Root.new(), "Manual", 7)

    assert.are.same(tostring(tree), "Named")
    assert.are.same(tree.flush_mode, "Manual")
    assert.are.same(tree.flush_layer, 7)

    tree:dispose()
  end)

  it("new_rejects_a_root_that_is_not_an_epoch", function()
    local err = assert.has_error(function()
        SpokeTree.new({})
      end)
    assert.is_truthy(tostring(err):find("SpokeTree.spawn expects an unattached Epoch root", 1, true), tostring(err))
  end)

  it("spawn_eager_uses_a_lower_flush_layer_than_spawn", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return nil
      end,
    })

    local eager = SpokeTree.spawn_eager(Root.new())
    local normal = SpokeTree.spawn(Root.new())

    assert.are.same(eager.flush_layer, -1)
    assert.are.same(normal.flush_layer, 0)
    assert.are.same(eager:compare_to(normal), -1)
    assert.are.same(normal:compare_to(eager), 1)

    eager:dispose()
    normal:dispose()
  end)

  it("spawn_variants_take_a_leading_name", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return nil
      end,
    })

    local spawned = SpokeTree.spawn("Spawned", Root.new())
    local eager = SpokeTree.spawn_eager("Eager", Root.new())
    local manual = SpokeTree.spawn_manual("Manual", Root.new())

    assert.are.same(tostring(spawned), "Spawned")
    assert.are.same(tostring(eager), "Eager")
    assert.are.same(tostring(manual), "Manual")
    assert.are.same(manual.flush_mode, "Manual")

    spawned:dispose()
    eager:dispose()
    manual:dispose()
  end)

  it("trees_on_one_layer_order_by_creation", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return nil
      end,
    })

    local first = SpokeTree.spawn(Root.new())
    local second = SpokeTree.spawn(Root.new())

    assert.are.same(first:compare_to(second), -1)
    assert.are.same(second:compare_to(first), 1)
    assert.are.same(first:compare_to(first), 0)

    first:dispose()
    second:dispose()
  end)

  it("drive_pending_without_a_command_leaves_the_queue_alone", function()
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

    local tree = SpokeTree.spawn_manual(Root.new())
    ports:request_tick()
    assert.is_true(tree:has_pending())

    -- A manual tree carries no command between explicit drives, so a pass that
    -- reaches it anyway must leave the queue untouched.
    local driven = 0
    tree:_drive_pending({
      tick_next = function()
        driven = driven + 1
      end,
    })

    assert.are.same(driven, 0)
    assert.are.same(ticks, 0)
    assert.is_true(tree:has_pending())

    tree:dispose()
  end)

end)
