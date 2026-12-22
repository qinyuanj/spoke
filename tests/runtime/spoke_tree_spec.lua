local Epoch = require("common.packages.spoke.runtime.epoch")
local LambdaEpoch = require("common.packages.spoke.runtime.lambda_epoch")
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

  it("spawn_rejects_an_already_attached_root", function()
    local root = LambdaEpoch.new("Root", function()
      return nil
    end)
    local first = SpokeTree.spawn(root)
    local err = assert.has_error(function()
      SpokeTree.spawn(root)
    end)
    assert.is_truthy(tostring(err):find("SpokeTree.spawn expects an unattached Epoch root", 1, true), tostring(err))
    first:dispose()
  end)

  it("dispose_detaches_three_level_subtree_in_reverse_order", function()
    local log = {}
    local tree = SpokeTree.spawn(LambdaEpoch.new("L1", function(s1)
      s1:on_cleanup(function()
        log[#log + 1] = "L1-clean"
      end)
      s1:call(LambdaEpoch.new("L2a", function(s2)
        s2:on_cleanup(function()
          log[#log + 1] = "L2a-clean"
        end)
        s2:call(LambdaEpoch.new("L3", function(s3)
          s3:on_cleanup(function()
            log[#log + 1] = "L3-clean"
          end)
          return nil
        end))
        return nil
      end))
      s1:call(LambdaEpoch.new("L2b", function(s2)
        s2:on_cleanup(function()
          log[#log + 1] = "L2b-clean"
        end)
        return nil
      end))
      return nil
    end))

    tree:dispose()
    assert.are.same(log, { "L2b-clean", "L3-clean", "L2a-clean", "L1-clean" })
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

  local function tracked_resource(tag, events)
    return {
      dispose = function()
        events[#events + 1] = tag
      end,
    }
  end

  local function rollback_constructors()
    return {
      { label = "spawn unnamed", call = function(root, services, options)
        return SpokeTree.spawn(root, services, options)
      end },
      { label = "spawn named", call = function(root, services, options)
        return SpokeTree.spawn("Named", root, services, options)
      end },
      { label = "spawn_eager unnamed", call = function(root, services, options)
        return SpokeTree.spawn_eager(root, services, options)
      end },
      { label = "spawn_eager named", call = function(root, services, options)
        return SpokeTree.spawn_eager("Eager", root, services, options)
      end },
      { label = "spawn_manual unnamed", call = function(root, services, options)
        return SpokeTree.spawn_manual(root, services, options)
      end },
      { label = "spawn_manual named", call = function(root, services, options)
        return SpokeTree.spawn_manual("Manual", root, services, options)
      end },
      { label = "new unnamed", call = function(root, services, options)
        return SpokeTree.new(root, "Auto", 0, services, options)
      end },
      { label = "new named", call = function(root, services, options)
        return SpokeTree.new("Custom", root, "Manual", 4, services, options)
      end },
    }
  end

  it("rollback_on_error rolls back failed root Init for every constructor form", function()
    for _, variant in ipairs(rollback_constructors()) do
      local events = {}
      local log_count = 0
      local depth_before = SpokeRuntime._frame_count
      local Root = Epoch.extend("FailingRoot", {
        init = function(_, s)
          s:use(tracked_resource("res1", events))
          s:on_cleanup(function()
            events[#events + 1] = "cleanup"
          end)
          s:use(tracked_resource("res2", events))
          error("root-boot-boom")
        end,
      })
      local services = {
        logger = {
          error = function()
            log_count = log_count + 1
          end,
        },
      }

      local results = table.pack(variant.call(Root.new(), services, { rollback_on_error = true }))
      local tree, err = results[1], results[2]
      assert.are.same(results.n, 2, variant.label)
      assert.is_true(SpokeException.is(err), variant.label)
      assert.are.same(err, tree.fault, variant.label)
      assert.is_truthy(tostring(err.cause):find("root-boot-boom", 1, true), variant.label)
      assert.is_true(tree.is_detached, variant.label)
      assert.is_true(tree.main.is_detached, variant.label)
      assert.is_true(log_count >= 1, variant.label)
      assert.are.same(SpokeRuntime._frame_count, depth_before, variant.label)

      assert.are.same(events, { "res2", "cleanup", "res1" }, variant.label)
      tree:dispose()
      tree:dispose()
      assert.are.same(events, { "res2", "cleanup", "res1" }, variant.label)
    end
  end)

  it("keeps default failure behavior unchanged for omitted, false, and non-true options", function()
    local option_cases = {
      { label = "omitted", options = nil, has_options_arg = false },
      { label = "nil", options = nil, has_options_arg = true },
      { label = "false", options = { rollback_on_error = false }, has_options_arg = true },
      { label = "non-boolean", options = { rollback_on_error = "yes" }, has_options_arg = true },
    }
    for _, variant in ipairs(rollback_constructors()) do
      for _, option_case in ipairs(option_cases) do
        local events = {}
        local log_count = 0
        local Root = Epoch.extend("DefaultFail", {
          init = function(_, s)
            s:use(tracked_resource("res1", events))
            s:use(tracked_resource("res2", events))
            error("default-boom")
          end,
        })
        local services = {
          logger = {
            error = function()
              log_count = log_count + 1
            end,
          },
        }
        local results
        if option_case.has_options_arg then
          results = table.pack(variant.call(Root.new(), services, option_case.options))
        else
          results = table.pack(variant.call(Root.new(), services))
        end
        local tree, err = results[1], results[2]
        assert.are.same(results.n, 1, variant.label .. " " .. option_case.label)
        assert.is_nil(err)
        assert.is_true(SpokeException.is(tree.fault))
        assert.is_false(tree.is_detached)
        assert.is_false(tree.main.is_detached)
        assert.are.same(events, {})
        assert.is_true(log_count >= 1)

        tree:dispose()
        assert.are.same(events, { "res2", "res1" })
        tree:dispose()
        assert.are.same(events, { "res2", "res1" })
      end
    end
  end)

  it("does not reinterpret a services table with rollback_on_error as options", function()
    local disposed = 0
    local Root = Epoch.extend("ServicesRoot", {
      init = function(_, s)
        assert.are.same(s:import("rollback_on_error"), true)
        s:use({ dispose = function() disposed = disposed + 1 end })
        error("services-not-options")
      end,
    })
    local services = {
      rollback_on_error = true,
      logger = { error = function() end },
    }

    local tree, extra = SpokeTree.spawn(Root.new(), services)

    assert.is_nil(extra)
    assert.is_false(tree.is_detached)
    assert.are.same(disposed, 0)
    tree:dispose()
    assert.are.same(disposed, 1)
  end)

  it("separates services injection from options in both positions", function()
    for _, variant in ipairs(rollback_constructors()) do
      local seen_service
      local disposed = 0
      local Root = Epoch.extend("ImportRoot", {
        init = function(_, s)
          seen_service = s:import("shared_value")
          s:use({ dispose = function() disposed = disposed + 1 end })
          if seen_service == "explode" then
            error("after-import")
          end
          return function() end
        end,
      })
      local ok_results = table.pack(variant.call(
        Root.new(),
        { shared_value = "healthy", logger = { error = function() end } },
        { rollback_on_error = true }))
      assert.are.same(ok_results.n, 1, variant.label)
      assert.are.same(seen_service, "healthy")
      assert.is_nil(ok_results[1].fault)
      assert.is_false(ok_results[1].is_detached)
      ok_results[1]:dispose()
      assert.are.same(disposed, 1)

      seen_service = nil
      local fail_results = table.pack(variant.call(
        Root.new(),
        { shared_value = "explode", logger = { error = function() end } },
        { rollback_on_error = true }))
      local tree, err = fail_results[1], fail_results[2]
      assert.are.same(fail_results.n, 2, variant.label)
      assert.are.same(seen_service, "explode")
      assert.are.same(err, tree.fault)
      assert.is_true(tree.is_detached)
      assert.are.same(disposed, 2)
    end
  end)

  it("leaves bootstrap options returning a single working tree on success", function()
    local auto_ticks = 0
    local AutoRoot = Epoch.extend("HealthyAuto", {
      init = function(_, s)
        s:use(tracked_resource("auto", {}))
        return function()
          auto_ticks = auto_ticks + 1
        end
      end,
    })
    local auto_tree, auto_err = SpokeTree.spawn(AutoRoot.new(), nil, { rollback_on_error = true })
    assert.is_nil(auto_err)
    assert.are.same(auto_ticks, 1)
    assert.is_nil(auto_tree.fault)
    assert.is_false(auto_tree.is_detached)

    local manual_ticks = 0
    local ManualRoot = Epoch.extend("HealthyManual", {
      init = function()
        return function()
          manual_ticks = manual_ticks + 1
        end
      end,
    })
    local manual_tree, manual_err = SpokeTree.spawn_manual(ManualRoot.new(), nil, { rollback_on_error = true })
    assert.is_nil(manual_err)
    manual_tree:flush()
    assert.are.same(manual_ticks, 1)

    auto_tree:dispose()
    manual_tree:dispose()
  end)

  it("rolls back ancestor and nested child resources on escaping child Init failure", function()
    local events = {}
    local child_epoch
    local Child = Epoch.extend("FailingChild", {
      init = function(_, s)
        s:use(tracked_resource("child-res", events))
        error("child-boot-boom")
      end,
    })
    local Root = Epoch.extend("ParentRoot", {
      init = function(_, s)
        s:use(tracked_resource("parent-res", events))
        child_epoch = Child.new()
        s:call(child_epoch)
        s:use(tracked_resource("never-registered", events))
      end,
    })

    local tree, err = SpokeTree.spawn(Root.new(), {
      logger = { error = function() end },
    }, { rollback_on_error = true })

    assert.are.same(err, tree.fault)
    assert.is_true(SpokeException.is(err))
    assert.is_true(tree.is_detached)
    assert.is_true(tree.main.is_detached)
    assert.is_true(child_epoch.is_detached)
    assert.are.same(events, { "child-res", "parent-res" })
    assert.are.same(SpokeRuntime._frame_count, 0)
    tree:dispose()
    assert.are.same(events, { "child-res", "parent-res" })
  end)

  it("does not roll back when user pcall catches a child Init error inside Init", function()
    local events = {}
    local caught
    local Child = Epoch.extend("CaughtChild", {
      init = function(_, s)
        s:use(tracked_resource("child-res", events))
        error("caught-child-boom")
      end,
    })
    local Root = Epoch.extend("CatchingRoot", {
      init = function(_, s)
        local ok, child_err = pcall(function()
          s:call(Child.new())
        end)
        caught = child_err
        assert.is_false(ok)
        s:use(tracked_resource("root-res", events))
      end,
    })

    local results = table.pack(SpokeTree.spawn(Root.new(), {
      logger = { error = function() end },
    }, { rollback_on_error = true }))

    assert.are.same(results.n, 1)
    local tree = results[1]
    assert.is_nil(tree.fault)
    assert.is_true(SpokeException.is(caught))
    assert.is_false(tree.is_detached)
    assert.is_false(tree.main.is_detached)
    assert.are.same(events, {})
    tree:dispose()
  end)

  it("restores outer virtual frames and supports healthy Auto and Manual trees afterward", function()
    local outer_frames_seen
    local Outer = Epoch.extend("OuterRoot", {
      init = function(_, _)
        local depth_before = SpokeRuntime._frame_count
        local Inner = Epoch.extend("InnerFail", {
          init = function(_, inner_s)
            inner_s:use(tracked_resource("inner", {}))
            error("nested-tree-boom")
          end,
        })
        local results = table.pack(SpokeTree.spawn(Inner.new(), {
          logger = { error = function() end },
        }, { rollback_on_error = true }))
        outer_frames_seen = {
          before = depth_before,
          after = SpokeRuntime._frame_count,
          count = results.n,
          detached = results[1] and results[1].is_detached,
        }
      end,
    })
    local outer_tree = SpokeTree.spawn_manual(Outer.new())
    outer_tree:flush()
    assert.are.same(outer_frames_seen.count, 2)
    assert.is_true(outer_frames_seen.detached)
    assert.is_true(outer_frames_seen.before > 0)
    assert.are.same(outer_frames_seen.after, outer_frames_seen.before)

    local auto_ticks = 0
    local HealthyAuto = Epoch.extend("AfterAuto", {
      init = function()
        return function() auto_ticks = auto_ticks + 1 end
      end,
    })
    local healthy_auto = SpokeTree.spawn(HealthyAuto.new())
    assert.are.same(auto_ticks, 1)

    local manual_ticks = 0
    local HealthyManual = Epoch.extend("AfterManual", {
      init = function()
        return function() manual_ticks = manual_ticks + 1 end
      end,
    })
    local healthy_manual = SpokeTree.spawn_manual(HealthyManual.new())
    healthy_manual:flush()
    assert.are.same(manual_ticks, 1)
    assert.are.same(SpokeRuntime._frame_count, 0)

    healthy_auto:dispose()
    healthy_manual:dispose()
    outer_tree:dispose()
  end)

  it("uses the rollback option selected before running Init", function()
    local options = { rollback_on_error = true }
    local root = LambdaEpoch.new(function(s)
      s:on_cleanup(function() end)
      options.rollback_on_error = false
      error("init-failed")
    end)
    local tree, err = SpokeTree.spawn_manual(root, { logger = { error = function() end } }, options)
    assert.is_true(tree.is_detached)
    assert.are.equal(tree.fault, err)
  end)

  it("rolls back even when logging and a cleanup callback throw", function()
    local cleaned = false
    local root = LambdaEpoch.new(function(s)
      s:on_cleanup(function() cleaned = true end)
      s:on_cleanup(function() error("cleanup-failed") end)
      error("init-failed")
    end)
    local old_log = SpokeError.log
    SpokeError.log = function() error("log-failed") end
    local ok, tree, err = pcall(SpokeTree.spawn_manual, root, nil, { rollback_on_error = true })
    SpokeError.log = old_log
    assert.is_true(ok, tostring(tree))
    assert.is_true(tree.is_detached)
    assert.are.equal(tree.fault, err)
    assert.is_true(cleaned)
  end)

  it("keeps Auto Tick faults outside bootstrap rollback", function()
    local root = LambdaEpoch.new(function()
      return function() error("tick-failed") end
    end)
    local tree, err = SpokeTree.spawn(root, { logger = { error = function() end } }, { rollback_on_error = true })
    assert.is_nil(err)
    assert.is_not_nil(tree.fault)
    assert.is_false(tree.is_detached)
    tree:dispose()
  end)

  it("rejects non-table options at the public entry before bootstrap", function()
    local init_calls = 0
    local Root = Epoch.extend("NeverInit", {
      init = function()
        init_calls = init_calls + 1
      end,
    })
    local bad_values = { "rollback", 123, true, function() end }

    for _, bad in ipairs(bad_values) do
      local calls = {
        function() SpokeTree.new(Root.new(), "Auto", 0, nil, bad) end,
        function() SpokeTree.new("N", Root.new(), "Manual", 2, nil, bad) end,
        function() SpokeTree.spawn(Root.new(), nil, bad) end,
        function() SpokeTree.spawn("N", Root.new(), nil, bad) end,
        function() SpokeTree.spawn_eager(Root.new(), nil, bad) end,
        function() SpokeTree.spawn_eager("N", Root.new(), nil, bad) end,
        function() SpokeTree.spawn_manual(Root.new(), nil, bad) end,
        function() SpokeTree.spawn_manual("N", Root.new(), nil, bad) end,
      }
      for _, call in ipairs(calls) do
        local ok, err = pcall(call)
        assert.is_false(ok)
        assert.is_truthy(tostring(err):find("options", 1, true), tostring(err))
      end
    end
    assert.are.same(init_calls, 0)
    assert.are.same(SpokeRuntime._frame_count, 0)
  end)
end)
