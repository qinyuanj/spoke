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

  local function failing_root(events, message)
    return Epoch.extend("FailingRoot", {
      init = function(_, s)
        s:use(tracked_resource("res1", events))
        s:on_cleanup(function()
          events[#events + 1] = "cleanup"
        end)
        s:use(tracked_resource("res2", events))
        error(message or "root-boot-boom")
      end,
    })
  end

  local function dispose_lookup_resource(events)
    local fail_lookup = false
    local resource = setmetatable({}, {
      __index = function(_, key)
        if key == "dispose" then
          if fail_lookup then
            error("dispose-lookup-boom")
          end
          return function()
            events[#events + 1] = "bad-resource"
          end
        end
      end,
    })
    return resource, function()
      fail_lookup = true
    end
  end

  local function logged_dispose_failure(messages)
    for index = 1, #messages do
      local message = messages[index]
      if message:find("Dispose failed in", 1, true)
        and message:find("dispose-lookup-boom", 1, true) then
        return true
      end
    end
    return false
  end

  it("create_rolls_back_failed_root_init_across_mode_layer_defaults", function()
    local cases = {
      { label = "auto default", mode = nil, layer = nil, expect_mode = "Auto", expect_layer = 0, expect_name = "SpokeTree" },
      { label = "manual default layer", mode = "Manual", layer = nil, expect_mode = "Manual", expect_layer = -math.maxinteger, expect_name = "SpokeTree" },
      { label = "explicit name mode layer", name = "Custom", mode = "Manual", layer = 4, expect_mode = "Manual", expect_layer = 4, expect_name = "Custom" },
      { label = "auto explicit layer", mode = "Auto", layer = -3, expect_mode = "Auto", expect_layer = -3, expect_name = "SpokeTree" },
    }
    for _, case in ipairs(cases) do
      local events = {}
      local log_count = 0
      local depth_before = SpokeRuntime._frame_count
      local Root = failing_root(events)
      local results = table.pack(SpokeTree.create({
        name = case.name,
        root = Root.new(),
        mode = case.mode,
        layer = case.layer,
        services = {
          logger = {
            error = function()
              log_count = log_count + 1
            end,
          },
        },
        options = { rollback_on_error = true },
      }))
      local tree, err = results[1], results[2]
      assert.are.same(results.n, 2, case.label)
      assert.is_true(SpokeException.is(err), case.label)
      assert.are.same(err, tree.fault, case.label)
      assert.is_truthy(tostring(err.cause):find("root-boot-boom", 1, true), case.label)
      assert.are.same(tree.flush_mode, case.expect_mode, case.label)
      assert.are.same(tree.flush_layer, case.expect_layer, case.label)
      assert.are.same(tostring(tree), case.expect_name, case.label)
      assert.is_true(tree.is_detached, case.label)
      assert.is_true(tree.main.is_detached, case.label)
      assert.is_true(log_count >= 1, case.label)
      assert.are.same(SpokeRuntime._frame_count, depth_before, case.label)
      assert.are.same(events, { "res2", "cleanup", "res1" }, case.label)
      tree:dispose()
      tree:dispose()
      assert.are.same(events, { "res2", "cleanup", "res1" }, case.label)
    end
  end)

  it("create_keeps_default_failure_behavior_unless_rollback_is_true", function()
    local option_cases = {
      { label = "omitted options" },
      { label = "nil options", include = true },
      { label = "empty options", options = {} },
      { label = "false rollback", options = { rollback_on_error = false } },
      { label = "string rollback", options = { rollback_on_error = "yes" } },
      { label = "numeric rollback", options = { rollback_on_error = 1 } },
    }
    for _, option_case in ipairs(option_cases) do
      local events = {}
      local log_count = 0
      local Root = failing_root(events, "default-boom")
      local config = {
        root = Root.new(),
        services = {
          logger = {
            error = function()
              log_count = log_count + 1
            end,
          },
        },
      }
      if option_case.include or option_case.options ~= nil then
        config.options = option_case.options
      end
      local results = table.pack(SpokeTree.create(config))
      local tree, err = results[1], results[2]
      assert.are.same(results.n, 1, option_case.label)
      assert.is_nil(err, option_case.label)
      assert.is_true(SpokeException.is(tree.fault), option_case.label)
      assert.is_false(tree.is_detached, option_case.label)
      assert.is_false(tree.main.is_detached, option_case.label)
      assert.are.same(events, {}, option_case.label)
      assert.is_true(log_count >= 1, option_case.label)
      tree:dispose()
      assert.are.same(events, { "res2", "cleanup", "res1" }, option_case.label)
      tree:dispose()
      assert.are.same(events, { "res2", "cleanup", "res1" }, option_case.label)
    end
  end)

  it("legacy_constructors_do_not_accept_trailing_options", function()
    local spawners = {
      function(root)
        return SpokeTree.spawn(root, nil, { rollback_on_error = true })
      end,
      function(root)
        return SpokeTree.spawn("Named", root, nil, { rollback_on_error = true })
      end,
      function(root)
        return SpokeTree.spawn_eager(root, nil, { rollback_on_error = true })
      end,
      function(root)
        return SpokeTree.spawn_eager("Eager", root, nil, { rollback_on_error = true })
      end,
      function(root)
        return SpokeTree.spawn_manual(root, nil, { rollback_on_error = true })
      end,
      function(root)
        return SpokeTree.spawn_manual("Manual", root, nil, { rollback_on_error = true })
      end,
      function(root)
        return SpokeTree.new(root, "Auto", 0, nil, { rollback_on_error = true })
      end,
      function(root)
        return SpokeTree.new("New", root, "Manual", 4, nil, { rollback_on_error = true })
      end,
    }
    for index, spawner in ipairs(spawners) do
      local events = {}
      local Root = failing_root(events, "legacy-boom")
      local tree, second = spawner(Root.new())
      assert.is_nil(second, "constructor " .. index)
      assert.is_true(SpokeException.is(tree.fault), "constructor " .. index)
      assert.is_false(tree.is_detached, "constructor " .. index)
      assert.are.same(events, {}, "constructor " .. index)
      tree:dispose()
      assert.are.same(events, { "res2", "cleanup", "res1" }, "constructor " .. index)
    end
  end)

  it("create_keeps_services_rollback_key_as_a_service", function()
    local disposed = 0
    local Root = Epoch.extend("ServicesRoot", {
      init = function(_, s)
        assert.are.same(s:import("rollback_on_error"), true)
        s:use({
          dispose = function()
            disposed = disposed + 1
          end,
        })
        error("services-not-options")
      end,
    })
    local results = table.pack(SpokeTree.create({
      root = Root.new(),
      services = {
        rollback_on_error = true,
        logger = { error = function() end },
      },
    }))
    assert.are.same(results.n, 1)
    local tree = results[1]
    assert.is_nil(results[2])
    assert.is_false(tree.is_detached)
    assert.are.same(disposed, 0)
    tree:dispose()
    assert.are.same(disposed, 1)
  end)

  it("create_success_with_rollback_returns_one_working_tree", function()
    local auto_ticks = 0
    local seen_token
    local auto_results = table.pack(SpokeTree.create({
      root = Epoch.extend("HealthyAuto", {
        init = function(_, s)
          seen_token = s:import("token")
          return function()
            auto_ticks = auto_ticks + 1
          end
        end,
      }).new(),
      services = {
        token = "ok",
        logger = { error = function() end },
      },
      options = { rollback_on_error = true },
    }))
    assert.are.same(auto_results.n, 1)
    assert.is_nil(auto_results[2])
    assert.are.same(seen_token, "ok")
    assert.are.same(auto_ticks, 1)
    local auto_tree = auto_results[1]
    assert.is_nil(auto_tree.fault)
    assert.is_false(auto_tree.is_detached)

    local manual_ticks = 0
    local manual_results = table.pack(SpokeTree.create({
      root = Epoch.extend("HealthyManual", {
        init = function()
          return function()
            manual_ticks = manual_ticks + 1
          end
        end,
      }).new(),
      mode = "Manual",
      options = { rollback_on_error = true },
    }))
    assert.are.same(manual_results.n, 1)
    assert.is_nil(manual_results[2])
    local manual_tree = manual_results[1]
    assert.are.same(manual_ticks, 0)
    manual_tree:flush()
    assert.are.same(manual_ticks, 1)
    assert.is_nil(manual_tree.fault)

    auto_tree:dispose()
    manual_tree:dispose()
  end)

  it("create_rolls_back_uncaught_nested_child_init_error", function()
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
    local results = table.pack(SpokeTree.create({
      root = Root.new(),
      services = { logger = { error = function() end } },
      options = { rollback_on_error = true },
    }))
    local tree, err = results[1], results[2]
    assert.are.same(results.n, 2)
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

  it("create_does_not_roll_back_when_user_pcall_catches_child_error", function()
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
    local results = table.pack(SpokeTree.create({
      root = Root.new(),
      services = { logger = { error = function() end } },
      options = { rollback_on_error = true },
    }))
    assert.are.same(results.n, 1)
    local tree = results[1]
    assert.is_nil(tree.fault)
    assert.is_true(SpokeException.is(caught))
    assert.is_false(tree.is_detached)
    assert.is_false(tree.main.is_detached)
    assert.are.same(events, {})
    tree:dispose()
  end)

  it("create_restores_frames_and_healthy_trees_work_after_rollback", function()
    local outer_frames_seen
    local Outer = Epoch.extend("OuterRoot", {
      init = function()
        local depth_before = SpokeRuntime._frame_count
        local Inner = Epoch.extend("InnerFail", {
          init = function(_, inner_s)
            inner_s:use(tracked_resource("inner", {}))
            error("nested-tree-boom")
          end,
        })
        local results = table.pack(SpokeTree.create({
          root = Inner.new(),
          services = { logger = { error = function() end } },
          options = { rollback_on_error = true },
        }))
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
    local healthy_auto = SpokeTree.spawn(Epoch.extend("AfterAuto", {
      init = function()
        return function()
          auto_ticks = auto_ticks + 1
        end
      end,
    }).new())
    assert.are.same(auto_ticks, 1)

    local manual_ticks = 0
    local healthy_manual = SpokeTree.spawn_manual(Epoch.extend("AfterManual", {
      init = function()
        return function()
          manual_ticks = manual_ticks + 1
        end
      end,
    }).new())
    healthy_manual:flush()
    assert.are.same(manual_ticks, 1)
    assert.are.same(SpokeRuntime._frame_count, 0)

    healthy_auto:dispose()
    healthy_manual:dispose()
    outer_tree:dispose()
  end)

  it("create_snapshots_rollback_option_before_init", function()
    local options = { rollback_on_error = true }
    local root = LambdaEpoch.new(function(s)
      s:on_cleanup(function() end)
      options.rollback_on_error = false
      error("init-failed")
    end)
    local results = table.pack(SpokeTree.create({
      root = root,
      services = { logger = { error = function() end } },
      options = options,
    }))
    local tree, err = results[1], results[2]
    assert.are.same(results.n, 2)
    assert.is_true(tree.is_detached)
    assert.are.equal(tree.fault, err)

    local options_off = { rollback_on_error = false }
    local off_results = table.pack(SpokeTree.create({
      root = LambdaEpoch.new(function()
        options_off.rollback_on_error = true
        error("init-failed-off")
      end),
      services = { logger = { error = function() end } },
      options = options_off,
    }))
    local off_tree, off_err = off_results[1], off_results[2]
    assert.are.same(off_results.n, 1)
    assert.is_nil(off_err)
    assert.is_false(off_tree.is_detached)
    assert.is_true(SpokeException.is(off_tree.fault))
    off_tree:dispose()
    assert.is_true(off_tree.is_detached)
  end)

  it("create_rollback_survives_logger_and_cleanup_errors", function()
    local events = {}
    local root = LambdaEpoch.new(function(s)
      s:use(tracked_resource("res1", events))
      s:on_cleanup(function()
        events[#events + 1] = "cleanup-throws"
        error("cleanup-failed")
      end)
      s:use(tracked_resource("res2", events))
      error("init-failed")
    end)
    local ok, results = pcall(function()
      return table.pack(SpokeTree.create({
        root = root,
        services = {
          logger = {
            error = function()
              error("log-failed")
            end,
          },
        },
        options = { rollback_on_error = true },
      }))
    end)
    assert.is_true(ok, tostring(results))
    local tree, err = results[1], results[2]
    assert.are.same(results.n, 2)
    assert.is_true(tree.is_detached)
    assert.are.equal(tree.fault, err)
    assert.are.same(events, { "res2", "cleanup-throws", "res1" })
  end)

  it("create_auto_tick_fault_is_outside_bootstrap_rollback", function()
    local root = LambdaEpoch.new(function()
      return function()
        error("tick-failed")
      end
    end)
    local results = table.pack(SpokeTree.create({
      root = root,
      services = { logger = { error = function() end } },
      options = { rollback_on_error = true },
    }))
    local tree, err = results[1], results[2]
    assert.are.same(results.n, 1)
    assert.is_nil(err)
    assert.is_not_nil(tree.fault)
    assert.is_false(tree.is_detached)
    tree:dispose()
  end)

  it("create_rejects_invalid_config_and_options_before_init", function()
    local init_calls = 0
    local depth_before = SpokeRuntime._frame_count
    local Root = Epoch.extend("NeverInit", {
      init = function()
        init_calls = init_calls + 1
      end,
    })
    local function new_root()
      return Root.new()
    end
    local nil_ok, nil_err = pcall(SpokeTree.create, nil)
    assert.is_false(nil_ok)
    assert.is_truthy(tostring(nil_err):find("config", 1, true), tostring(nil_err))
    local bad_configs = { "config", 123, true, function() end }
    for _, bad in ipairs(bad_configs) do
      local ok, err = pcall(SpokeTree.create, bad)
      assert.is_false(ok, "bad config " .. type(bad))
      assert.is_truthy(tostring(err):find("config", 1, true), tostring(err))
    end
    local unknown_fields = {
      { field = "rollback_on_error", value = true },
      { field = "extra", value = 1 },
    }
    for _, case in ipairs(unknown_fields) do
      local config = { root = new_root() }
      config[case.field] = case.value
      local ok, err = pcall(SpokeTree.create, config)
      assert.is_false(ok, case.field)
      assert.is_truthy(tostring(err):find("unknown config field", 1, true), tostring(err))
      assert.is_truthy(tostring(err):find(case.field, 1, true), tostring(err))
    end
    local invalid_fields = {
      { field = "name", bad = 123, expected = "name must be a string or nil" },
      { field = "name", bad = true, expected = "name must be a string or nil" },
      { field = "mode", bad = "manual", expected = "mode must be" },
      { field = "mode", bad = 1, expected = "mode must be" },
      { field = "layer", bad = 1.5, expected = "layer must be an integer or nil" },
      { field = "layer", bad = "0", expected = "layer must be an integer or nil" },
      { field = "services", bad = "services", expected = "services must be a table or nil" },
      { field = "services", bad = 123, expected = "services must be a table or nil" },
    }
    for _, case in ipairs(invalid_fields) do
      local config = { root = new_root() }
      config[case.field] = case.bad
      local ok, err = pcall(SpokeTree.create, config)
      assert.is_false(ok, case.field .. "=" .. tostring(case.bad))
      assert.is_truthy(tostring(err):find(case.expected, 1, true), tostring(err))
    end
    local bad_options = { "rollback", 123, true, function() end }
    for _, bad in ipairs(bad_options) do
      local ok, err = pcall(SpokeTree.create, {
        root = new_root(),
        options = bad,
      })
      assert.is_false(ok, "bad options " .. type(bad))
      local expected = "options must be a table or nil, got " .. type(bad)
      assert.is_truthy(tostring(err):find(expected, 1, true), tostring(err))
    end
    local root_ok, root_err = pcall(SpokeTree.create, {})
    assert.is_false(root_ok)
    assert.is_truthy(tostring(root_err):find("unattached Epoch root", 1, true), tostring(root_err))
    assert.are.same(init_calls, 0)
    assert.are.same(SpokeRuntime._frame_count, depth_before)
  end)

  it("require_as_final_argument_works_for_legacy_constructors_and_create", function()
    local module_counter = 0
    local function with_cold_module(run)
      module_counter = module_counter + 1
      local module_name = "spoke_test_cold_require_" .. module_counter
      local original_searchers = package.searchers
      local original_loaded = package.loaded[module_name]
      local searchers = {}
      for index = 1, #original_searchers do
        searchers[index] = original_searchers[index]
      end
      searchers[#searchers + 1] = function(name)
        if name == module_name then
          return function()
            return { token = "from-require" }
          end, "loader-data-string"
        end
      end
      package.searchers = searchers
      package.loaded[module_name] = nil
      local ok, result = pcall(run, module_name)
      package.searchers = original_searchers
      package.loaded[module_name] = original_loaded
      if not ok then
        error(result, 0)
      end
      return result
    end

    with_cold_module(function(module_name)
      local probe = table.pack(require(module_name))
      assert.are.same(probe.n, 2)
      assert.are.same(type(probe[1]), "table")
      assert.are.same(probe[2], "loader-data-string")

      local seen = {}
      local Root = Epoch.extend("RequireRoot", {
        init = function(_, s)
          seen[#seen + 1] = s:import("token")
        end,
      })
      local function make_root()
        return Root.new()
      end
      local trees = {}
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.spawn(make_root(), require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.spawn("NamedSpawn", make_root(), require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.spawn_eager(make_root(), require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.spawn_eager("NamedEager", make_root(), require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.spawn_manual(make_root(), require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.spawn_manual("NamedManual", make_root(), require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.new(make_root(), "Auto", 0, require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.new("NamedNew", make_root(), "Manual", 4, require(module_name))
      package.loaded[module_name] = nil
      trees[#trees + 1] = SpokeTree.create({
        root = make_root(),
        services = require(module_name),
      })
      assert.are.same(#seen, 9)
      for index = 1, #seen do
        assert.are.same(seen[index], "from-require", "constructor " .. index)
      end
      for index = 1, #trees do
        assert.is_nil(trees[index].fault, "constructor " .. index)
        assert.is_false(trees[index].is_detached, "constructor " .. index)
        trees[index]:dispose()
      end
    end)
    assert.is_nil(package.loaded["spoke_test_cold_require_" .. module_counter])
  end)

  it("rollback_reports_dispose_lookup_error_and_still_runs_other_attachments", function()
    local events = {}
    local resource, fail_lookup = dispose_lookup_resource(events)
    local logged = {}
    local Root = Epoch.extend("LookupFailRoot", {
      init = function(_, s)
        s:on_cleanup(function()
          events[#events + 1] = "early-cleanup"
        end)
        s:use(resource)
        s:on_cleanup(function()
          events[#events + 1] = "late-cleanup"
        end)
        s:use(tracked_resource("late-resource", events))
        fail_lookup()
        error("root-boot-boom")
      end,
    })
    local results = table.pack(SpokeTree.create({
      root = Root.new(),
      services = {
        logger = {
          error = function(_, message)
            logged[#logged + 1] = message
          end,
        },
      },
      options = { rollback_on_error = true },
    }))
    local tree, err = results[1], results[2]
    assert.are.same(results.n, 2)
    assert.are.same(err, tree.fault)
    assert.is_true(tree.is_detached)
    assert.is_true(tree.main.is_detached)
    assert.are.same(events, { "late-resource", "late-cleanup", "early-cleanup" })
    assert.is_true(logged_dispose_failure(logged))
    tree:dispose()
    assert.are.same(events, { "late-resource", "late-cleanup", "early-cleanup" })
  end)

  it("dispose_reports_dispose_lookup_error_without_escaping", function()
    local events = {}
    local resource, fail_lookup = dispose_lookup_resource(events)
    local logged = {}
    local Root = Epoch.extend("LookupDisposeRoot", {
      init = function(_, s)
        s:on_cleanup(function()
          events[#events + 1] = "early-cleanup"
        end)
        s:use(resource)
        s:on_cleanup(function()
          events[#events + 1] = "late-cleanup"
        end)
        s:use(tracked_resource("late-resource", events))
      end,
    })
    local tree = SpokeTree.spawn_manual(Root.new(), {
      logger = {
        error = function(_, message)
          logged[#logged + 1] = message
        end,
      },
    })
    fail_lookup()
    local ok, err = pcall(function()
      tree:dispose()
    end)
    assert.is_true(ok, tostring(err))
    assert.is_true(tree.is_detached)
    assert.is_true(tree.main.is_detached)
    assert.are.same(events, { "late-resource", "late-cleanup", "early-cleanup" })
    assert.is_true(logged_dispose_failure(logged))
  end)

  it("create_rollback_detaches_root_and_finishes_lifo_when_tostring_throws", function()
    local events = {}
    local resource, fail_lookup = dispose_lookup_resource(events)
    local Root = Epoch.extend("BadTostringRoot", {
      __tostring = function()
        error("tostring-boom")
      end,
      init = function(_, s)
        s:on_cleanup(function()
          events[#events + 1] = "early-cleanup"
        end)
        s:use(resource)
        s:on_cleanup(function()
          events[#events + 1] = "late-cleanup"
        end)
        s:use(tracked_resource("late-resource", events))
        fail_lookup()
        error("root-boot-boom")
      end,
    })
    local ok, results = pcall(function()
      return table.pack(SpokeTree.create({
        root = Root.new(),
        services = { logger = { error = function() end } },
        options = { rollback_on_error = true },
      }))
    end)
    assert.is_true(ok, tostring(results))
    local tree, err = results[1], results[2]
    assert.are.same(results.n, 2)
    assert.are.same(err, tree.fault)
    assert.is_true(tree.is_detached)
    assert.is_true(tree.main.is_detached)
    assert.are.same(events, { "late-resource", "late-cleanup", "early-cleanup" })
    tree:dispose()
    assert.are.same(events, { "late-resource", "late-cleanup", "early-cleanup" })
  end)

  it("create_default_returns_faulted_tree_when_logger_error_lookup_throws", function()
    local modes = { { label = "auto default" }, { label = "auto explicit", mode = "Auto" }, { label = "manual", mode = "Manual" } }
    for _, case in ipairs(modes) do
      local events = {}
      local logger = setmetatable({}, {
        __index = function()
          error("logger-error-lookup-boom")
        end,
      })
      local ok, results = pcall(function()
        return table.pack(SpokeTree.create({
          root = failing_root(events, "default-logger-boom").new(),
          mode = case.mode,
          services = { logger = logger },
        }))
      end)
      assert.is_true(ok, case.label .. ": " .. tostring(results))
      assert.are.same(results.n, 1, case.label)
      assert.is_nil(results[2], case.label)
      local tree = results[1]
      assert.is_true(SpokeException.is(tree.fault), case.label)
      assert.is_false(tree.is_detached, case.label)
      assert.is_false(tree.main.is_detached, case.label)
      assert.are.same(events, {}, case.label)
      tree:dispose()
      assert.are.same(events, { "res2", "cleanup", "res1" }, case.label)
    end
  end)

  it("create_config_validation_uses_raw_keys_and_single_field_snapshot", function()
    local init_calls = 0
    local Root = Epoch.extend("MetaConfigRoot", {
      init = function()
        init_calls = init_calls + 1
      end,
    })
    local hidden = setmetatable({
      root = Root.new(),
      rollback_on_error = true,
    }, {
      __pairs = function()
        return next, {}, nil
      end,
    })
    local hidden_ok, hidden_err = pcall(SpokeTree.create, hidden)
    assert.is_false(hidden_ok)
    assert.is_truthy(tostring(hidden_err):find("unknown config field", 1, true), tostring(hidden_err))
    assert.is_truthy(tostring(hidden_err):find("rollback_on_error", 1, true), tostring(hidden_err))

    local mode_reads = 0
    local dynamic = setmetatable({ root = Root.new() }, {
      __index = function(_, key)
        if key == "mode" then
          mode_reads = mode_reads + 1
          return mode_reads == 1 and "Manual" or "Invalid"
        end
        return nil
      end,
    })
    local dynamic_tree = SpokeTree.create(dynamic)
    assert.are.same(mode_reads, 1)
    assert.are.same(dynamic_tree.flush_mode, "Manual")
    assert.are.same(dynamic_tree.flush_layer, -math.maxinteger)
    assert.is_nil(dynamic_tree.fault)
    dynamic_tree:dispose()

    local defaults = setmetatable({ root = Root.new() }, {
      __index = function(_, key)
        if key == "name" then return "MetaDefault" end
        if key == "mode" then return "Manual" end
        if key == "layer" then return 6 end
        return nil
      end,
    })
    local defaults_tree = SpokeTree.create(defaults)
    assert.are.same(tostring(defaults_tree), "MetaDefault")
    assert.are.same(defaults_tree.flush_mode, "Manual")
    assert.are.same(defaults_tree.flush_layer, 6)
    assert.is_nil(defaults_tree.fault)
    defaults_tree:dispose()
    assert.are.same(init_calls, 2)
  end)

end)
