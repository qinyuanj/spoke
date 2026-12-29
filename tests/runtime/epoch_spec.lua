local Epoch = require("common.packages.spoke.runtime.epoch")
local EpochFrame = require("common.packages.spoke.runtime.epoch_frame")
local SpokeHandle = require("common.packages.spoke.runtime.spoke_handle")
local SpokeException = require("common.packages.spoke.runtime.spoke_exception")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local BuilderSealing = require("tests.support.builder_sealing")

local assert_sealed = BuilderSealing.assert_sealed

local function attach_root(epoch, services, tree)
  epoch:_attach(nil, 0, nil, services, tree or epoch)
  return epoch
end

describe("Epoch", function()

  it("init_runs_synchronously_and_call_attaches_child_immediately", function()
    local log = {}
    local Child = Epoch.extend("Child", {
      init = function()
        log[#log + 1] = "child-init"
      end,
    })
    local Parent = Epoch.extend("Parent", {
      init = function(_, s)
        log[#log + 1] = "parent-init-before-call"
        s:call(Child.new())
        log[#log + 1] = "parent-init-after-call"
      end,
    })

    attach_root(Parent.new())

    assert.are.same(log, {
      "parent-init-before-call",
      "child-init",
      "parent-init-after-call",
    })
  end)

  it("tick_is_deferred_until_driven", function()
    local init_ran = false
    local tick_ran = false
    local Root = Epoch.extend("Root", {
      init = function()
        init_ran = true
        return function()
          tick_ran = true
        end
      end,
    })

    local root = attach_root(Root.new())
    assert.is_true(init_ran)
    assert.is_false(tick_ran)

    root:_tick()

    assert.is_true(tick_ran)
  end)

  it("tick_rolls_back_tick_attachments_but_keeps_init_attachments", function()
    local log = {}
    local tick_number = 0
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:on_cleanup(function()
          log[#log + 1] = "init-cleanup"
        end)
        return function(s)
          local current = tick_number
          tick_number = tick_number + 1
          log[#log + 1] = "tick:" .. current
          s:on_cleanup(function()
            log[#log + 1] = "tick-cleanup:" .. current
          end)
        end
      end,
    })

    local root = attach_root(Root.new())
    root:_tick()
    root:_tick()
    root:detach()

    assert.are.same(log, {
      "tick:0",
      "tick-cleanup:0",
      "tick:1",
      "tick-cleanup:1",
      "init-cleanup",
    })
  end)

  it("tick_children_are_detached_before_the_next_tick", function()
    local log = {}
    local Child = Epoch.extend("Child", {
      init = function(_, s)
        s:on_cleanup(function()
          log[#log + 1] = "child-cleanup"
        end)
      end,
    })
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        return function(tick_s)
          tick_s:call(Child.new())
          log[#log + 1] = "root-tick"
        end
      end,
    })

    local root = attach_root(Root.new())
    root:_tick()
    root:_tick()

    assert.are.same(log, {
      "root-tick",
      "child-cleanup",
      "root-tick",
    })
  end)

  it("use_disposes_a_spoke_handle_on_detach", function()
    local disposed = 0
    local handle = SpokeHandle.of("resource", function(id)
      assert.are.same(id, "resource")
      disposed = disposed + 1
    end)
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:use(handle)
      end,
    })

    local root = attach_root(Root.new())
    assert.are.same(disposed, 0)
    root:detach()
    assert.are.same(disposed, 1)
  end)

  it("spoke_handle_disposal_is_idempotent_and_default_is_safe", function()
    local disposed = 0
    local handle = SpokeHandle.of(1, function()
      disposed = disposed + 1
    end)

    handle:dispose()
    handle:dispose()
    SpokeHandle.new():dispose()

    assert.are.same(disposed, 1)
  end)

  it("exports_are_visible_only_to_later_siblings", function()
    local early_saw = nil
    local late_saw = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:call(Epoch.extend("Early", {
          init = function(_, child_s)
            early_saw = child_s:try_import("hello")
          end,
        }).new())
        s:export("hello", "world")
        s:call(Epoch.extend("Late", {
          init = function(_, child_s)
            local found, value = child_s:try_import("hello")
            late_saw = found and value
          end,
        }).new())
      end,
    })

    attach_root(Root.new())

    assert.is_false(early_saw)
    assert.are.same(late_saw, "world")
  end)

  it("import_walks_ancestors_and_nearest_export_shadows", function()
    local imported = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:export("service", "root")
        s:call(Epoch.extend("Child", {
          init = function(_, child_s)
            child_s:export("service", "child")
            child_s:call(Epoch.extend("Grandchild", {
              init = function(_, grandchild_s)
                imported = grandchild_s:import("service")
              end,
            }).new())
          end,
        }).new())
      end,
    })

    attach_root(Root.new())

    assert.are.same(imported, "child")
  end)

  it("services_are_exported_before_root_init", function()
    local imported = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        imported = s:import("logger")
      end,
    })

    attach_root(Root.new(), { logger = "service" })

    assert.are.same(imported, "service")
  end)

  it("try_import_distinguishes_exported_nil_from_missing", function()
    local found = false
    local value = "sentinel"
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:export("optional", nil)
        found, value = s:try_import("optional")
      end,
    })

    attach_root(Root.new())

    assert.is_true(found)
    assert.is_nil(value)
  end)

  it("extension_constructor_can_accept_an_optional_name", function()
    local Custom = Epoch.extend("Custom", {
      constructor = function(self, value)
        self.value = value
      end,
    })

    local epoch = Custom.new("Named", 42)

    assert.are.same(epoch.name, "Named")
    assert.are.same(epoch.value, 42)
  end)

  it("import_missing_key_raises", function()
    local captured = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        local ok, err = pcall(function()
          s:import("missing")
        end)
        captured = not ok and err
      end,
    })

    attach_root(Root.new())

    assert.is_truthy((captured):find("Failed to import: missing", 1, true))
  end)

  it("captured_builder_is_sealed_after_init", function()
    local captured = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        captured = s
      end,
    })

    attach_root(Root.new())

    local ok = pcall(function()
      captured:on_cleanup(function() end)
    end)
    assert.is_false(ok)
  end)

  it("captured_ports_request_ticks_and_coalesces_until_tick", function()
    local scheduler = { calls = 0 }
    function scheduler:_schedule(epoch)
      self.calls = self.calls + 1
      self.last = epoch
    end
    local ports = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        ports = s:ports()
      end,
    })

    local root = attach_root(Root.new(), nil, scheduler)
    assert.are.same(scheduler.calls, 1, "Init should auto-arm the first tick")
    assert.are.same(scheduler.last, root)

    ports:request_tick()
    ports:request_tick()
    assert.are.same(scheduler.calls, 1)

    root:_tick()
    ports:request_tick()
    assert.are.same(scheduler.calls, 2)

    root:detach()
    ports:request_tick()
    assert.are.same(scheduler.calls, 2)
  end)

  it("request_tick_is_deferred_until_the_owner_frame_pops", function()
    local scheduler = { calls = 0 }
    function scheduler:_schedule()
      self.calls = self.calls + 1
    end
    local ports
    local calls_during_init
    local calls_during_tick
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        ports = s:ports()
        ports:request_tick()
        calls_during_init = scheduler.calls
        return function()
          ports:request_tick()
          calls_during_tick = scheduler.calls
        end
      end,
    })

    local root = attach_root(Root.new(), nil, scheduler)
    assert.are.same(calls_during_init, 0)
    assert.are.same(scheduler.calls, 1)

    root:_tick()
    assert.are.same(calls_during_tick, 1)
    assert.are.same(scheduler.calls, 2)
  end)

  it("parent_builder_cannot_mutate_while_child_init_is_on_top", function()
    local parent_builder
    local mutation_allowed
    local Child = Epoch.extend("Child", {
      init = function()
        mutation_allowed = pcall(function()
          parent_builder:on_cleanup(function() end)
        end)
      end,
    })
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        parent_builder = s
        s:call(Child.new())
      end,
    })

    attach_root(Root.new())

    assert.is_false(mutation_allowed)
  end)

  it("attachment_slots_generate_execution_coordinates", function()
    local first_child = nil
    local second_child = nil
    local Child = Epoch.extend("Child", {})
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:on_cleanup(function() end)
        s:export("value", true)
        s:use(function() end)
        first_child = s:call(Child.new())
        second_child = s:call(Child.new())
      end,
    })

    local root = attach_root(Root.new())

    assert.is_true(first_child:compare_to(second_child) < 0)
    assert.is_true(first_child:compare_to(root) < 0)
  end)

  it("coordinate_comparison_falls_back_for_wide_attachment_lists", function()
    local first_child = nil
    local wide_child = nil
    local Child = Epoch.extend("Child", {})
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        for index = 0, 256 do
          local child = s:call(Child.new())
          if index == 0 then
            first_child = child
          elseif index == 256 then
            wide_child = child
          end
        end
      end,
    })

    attach_root(Root.new())

    assert.is_false(wide_child._tick_cursor:is_valid())
    assert.is_true(first_child:compare_to(wide_child) < 0)
    assert.is_true(wide_child:compare_to(first_child) > 0)
    assert.are.same(wide_child:compare_to(wide_child), 0)
  end)

  it("coordinate_comparison_falls_back_for_deep_trees", function()
    local left_leaf = nil
    local right_leaf = nil
    local function chain(level, sink)
      return Epoch.extend("Node" .. level, {
        init = function(self, s)
          if level == 17 then
            sink(self)
          else
            s:call(chain(level + 1, sink))
          end
        end,
      }).new()
    end
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:call(chain(0, function(leaf)
          left_leaf = leaf
        end))
        s:call(chain(0, function(leaf)
          right_leaf = leaf
        end))
      end,
    })

    attach_root(Root.new())

    assert.is_false(left_leaf._tick_cursor:is_valid())
    assert.is_false(right_leaf._tick_cursor:is_valid())
    assert.is_true(left_leaf:compare_to(right_leaf) < 0)
    assert.is_true(right_leaf:compare_to(left_leaf) > 0)
  end)

  it("detach_unwinds_mixed_attachments_in_reverse_order", function()
    local log = {}
    local Child = Epoch.extend("Child", {
      init = function(_, s)
        s:on_cleanup(function()
          log[#log + 1] = "child-cleanup"
        end)
      end,
    })
    local function resource(name)
      return {
        dispose = function()
          log[#log + 1] = name
        end,
      }
    end
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:call(Child.new())
        s:use(resource("resource-a"))
        s:on_cleanup(function()
          log[#log + 1] = "cleanup-mid"
        end)
        s:use(resource("resource-b"))
        s:call(Child.new())
      end,
    })

    local root = attach_root(Root.new())
    root:detach()

    assert.are.same(log, {
      "child-cleanup",
      "resource-b",
      "cleanup-mid",
      "resource-a",
      "child-cleanup",
    })
  end)

  it("detach_requested_during_init_waits_until_init_finishes", function()
    local log = {}
    local Root = Epoch.extend("Root", {
      init = function(self, s)
        s:on_cleanup(function()
          log[#log + 1] = "first"
        end)
        self:detach()
        s:on_cleanup(function()
          log[#log + 1] = "second"
        end)
      end,
    })

    local root = attach_root(Root.new())

    assert.is_true(root.is_detached)
    assert.are.same(log, { "second", "first" })
  end)

  it("detach_requested_during_tick_waits_until_tick_finishes", function()
    local log = {}
    local root = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:on_cleanup(function()
          log[#log + 1] = "cleanup"
        end)
        return function(tick_s)
          log[#log + 1] = "tick"
          root:detach()
          tick_s:on_cleanup(function()
            log[#log + 1] = "tick-cleanup"
          end)
        end
      end,
    })

    root = attach_root(Root.new())
    root:_tick()

    assert.is_true(root.is_detached)
    assert.are.same(log, { "tick", "tick-cleanup", "cleanup" })
  end)

  it("child_detach_errors_are_logged_and_do_not_stop_parent_teardown", function()
    local cleaned = false
    local logged = 0
    local previous_logger = Epoch._log_error
    Epoch._log_error = function()
      logged = logged + 1
    end
    local child
    local Child = Epoch.extend("Child", {})
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        child = s:call(Child.new())
        s:on_cleanup(function()
          cleaned = true
        end)
      end,
    })

    local root = attach_root(Root.new())
    child.detach = function()
      error("child-detach-boom")
    end
    root:detach()
    Epoch._log_error = previous_logger

    assert.is_true(root.is_detached)
    assert.is_true(cleaned)
    assert.are.same(logged, 1)
  end)

  it("faulted_epoch_stops_future_tick_requests", function()
    local scheduler = { calls = 0 }
    function scheduler:_schedule()
      self.calls = self.calls + 1
    end
    local ports = nil
    local ticks = 0
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        ports = s:ports()
        return function()
          ticks = ticks + 1
          error("tick-boom")
        end
      end,
    })

    local root = attach_root(Root.new(), nil, scheduler)
    local ok = pcall(function()
      root:_tick()
    end)
    assert.is_false(ok)
    assert.is_not_nil(root.fault)
    assert.is_true(SpokeException.is(root.fault))
    assert.is_truthy((root.fault.cause):find("tick-boom", 1, true))
    assert.are.same(ticks, 1)

    ports:request_tick()
    root:_tick()
    assert.are.same(scheduler.calls, 1)
    assert.are.same(ticks, 1)
  end)

  it("init_failure_wraps_and_retains_partial_attachments_for_cleanup", function()
    local cleaned = false
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:on_cleanup(function()
          cleaned = true
        end)
        error("init-boom")
      end,
    })
    local root = Root.new()

    local ok = pcall(function()
      attach_root(root)
    end)

    assert.is_false(ok)
    assert.is_true(SpokeException.is(root.fault))
    assert.is_truthy((root.fault.cause):find("init-boom", 1, true))
    root:detach()
    assert.is_true(cleaned)
  end)

  it("cleanup_failures_are_logged_and_do_not_stop_unwinding", function()
    local last_ran = false
    local logged = 0
    local previous_logger = Epoch._log_error
    Epoch._log_error = function()
      logged = logged + 1
    end
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:on_cleanup(function()
          last_ran = true
        end)
        s:on_cleanup(function()
          error("cleanup-boom")
        end)
      end,
    })

    local root = attach_root(Root.new())
    root:detach()
    Epoch._log_error = previous_logger

    assert.is_true(last_ran)
    assert.are.same(logged, 1)
  end)

  it("detached_epoch_cannot_be_attached_again", function()
    local child = Epoch.extend("Child", {}).new()
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:call(child)
      end,
    })
    local root = attach_root(Root.new())
    root:detach()

    local second_root = Epoch.extend("SecondRoot", {
      init = function(_, s)
        s:call(child)
      end,
    }).new()
    local ok = pcall(function()
      attach_root(second_root)
    end)

    assert.is_false(ok)
  end)

-- #36: an init that returns a non-function, non-nil value faults at attach
-- time with a clear type message, instead of surfacing as an obscure
-- "attempt to call" error on the first tick.
  it("init_non_function_return_faults_at_attach", function()
    local Root = Epoch.extend("Root", {
      init = function()
        return true
      end,
    })
    local root = Root.new()

    local ok = pcall(function()
      attach_root(root)
    end)

    assert.is_false(ok)
    assert.is_true(SpokeException.is(root.fault))
    assert.is_truthy((root.fault.cause):find("tick function or nil", 1, true))
    assert.is_truthy((root.fault.cause):find("boolean", 1, true))
  end)

-- #41: an epoch attached while already attached to a live parent must fault
-- the tree with a wrapped SpokeException (upstream
-- Call_AlreadyAttachedEpoch_FaultsTheTree).
  it("attaching_to_two_live_parents_faults_the_tree", function()
    local child = Epoch.extend("Child", {}).new()
    local first_root = Epoch.extend("FirstRoot", {
      init = function(_, s)
        s:call(child)
      end,
    }).new()
    local root = attach_root(first_root)

    local second_root = Epoch.extend("SecondRoot", {
      init = function(_, s)
        s:call(child)
      end,
    }).new()
    local ok = pcall(function()
      attach_root(second_root)
    end)

    assert.is_false(ok)
    assert.is_true(SpokeException.is(second_root.fault))
    assert.is_truthy((tostring(second_root.fault)):find("already attached", 1, true))

    root:detach()
    assert.is_true(root.is_detached)
  end)

-- #41: import must walk up multiple levels through export-less nodes
-- (upstream Import_WalksUp_ToAncestor); an import that only searched the
-- immediate parent would fail here.
  it("import_walks_up_multiple_levels_through_exportless_nodes", function()
    local imported = nil
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:export("service", "deep")
        s:call(Epoch.extend("Middle", {
          init = function(_, middle_s)
            -- no export on this node
            middle_s:call(Epoch.extend("Leaf", {
              init = function(_, leaf_s)
                imported = leaf_s:import("service")
              end,
            }).new())
          end,
        }).new())
      end,
    })

    attach_root(Root.new())

    assert.are.same(imported, "deep")
  end)

-- #41: a throwing `use` resource dispose is swallowed and subsequent
-- cleanups still run (upstream DisposeException_IsSwallowed_AndSubsequentCleanupsStillRun).
  it("dispose_error_is_swallowed_and_later_cleanups_still_run", function()
    local cleaned = false
    local previous_logger = Epoch._log_error
    local logged = 0
    Epoch._log_error = function()
      logged = logged + 1
    end

    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:use({
          dispose = function()
            error("dispose-boom")
          end,
        })
        s:on_cleanup(function()
          cleaned = true
        end)
      end,
    })

    local root = attach_root(Root.new())
    root:detach()
    Epoch._log_error = previous_logger

    assert.is_true(cleaned)
    assert.are.same(logged, 1)
  end)

  it("compare_to_across_standalone_epochs_returns_zero_without_recursing", function()
    local first = attach_root(Epoch.new("First"))
    local second = attach_root(Epoch.new("Second"))

    assert.are.same(first:compare_to(second), 0)
    assert.are.same(second:compare_to(first), 0)

    first:detach()
    second:detach()
  end)

  it("standalone_child_cleanup_failure_passes_message_and_error_to_fallback_logger", function()
    local captured = {}
    local previous_logger = Epoch._log_error
    Epoch._log_error = function(message, error_value)
      captured[#captured + 1] = { message = message, error_value = error_value }
    end

    local Child = Epoch.extend("Child", {
      init = function(_, s)
        s:on_cleanup(function()
          error("child-cleanup-boom")
        end)
      end,
    })
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:call(Child.new())
      end,
    })

    local root = attach_root(Root.new())
    root:detach()
    Epoch._log_error = previous_logger

    assert.are.same(#captured, 1)
    assert.are.same(type(captured[1].message), "string")
    assert.is_truthy(captured[1].message:find("Child", 1, true))
    assert.is_truthy(tostring(captured[1].error_value):find("child-cleanup-boom", 1, true))
  end)

  it("deferred_detach_blocks_request_tick_queued_earlier_in_same_frame", function()
    local scheduler = { calls = 0 }
    function scheduler:_schedule()
      self.calls = self.calls + 1
    end
    local ports
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        ports = s:ports()
        return function(tick_s)
          ports:request_tick()
          tick_s._owner:detach()
        end
      end,
    })

    local root = attach_root(Root.new(), nil, scheduler)
    assert.are.same(scheduler.calls, 1)

    root:_tick()
    assert.is_true(root.is_detached)
    assert.are.same(scheduler.calls, 1)
  end)

  it("tick_builder_from_run_1_is_sealed_during_run_2_and_blocks_mutations", function()
    local scheduler = { calls = 0 }
    function scheduler:_schedule()
      self.calls = self.calls + 1
    end
    local owner
    local ports
    local builders = {}
    local observed = {}
    local Root = Epoch.extend("Root", {
      auto_arm_tick_after_init = false,
      init = function(self, s)
        owner = self
        ports = s:ports()
        return function(tick_s)
          builders[#builders + 1] = tick_s
          if #builders == 2 then
            local first = builders[1]
            local child = Epoch.new("late-child")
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
            assert_sealed(function() first:export("late-key", 1) end)
            assert_sealed(function() first:ports() end)
            observed.child_unattached = child._attached == false
            observed.attachments_unchanged = #owner._attachments == attachments_before
            observed.resource_not_disposed = not probe_resource_disposed
            observed.cleanup_not_run = not cleanup_ran
          end
        end
      end,
    })
    local root = attach_root(Root.new(), nil, scheduler)
    root:_tick()
    assert.are.same(#builders, 1)
    assert_sealed(function() builders[1]:on_cleanup(function() end) end)
    root:_tick()
    assert.are.same(#builders, 2)
    assert.is_true(observed.child_unattached)
    assert.is_true(observed.attachments_unchanged)
    assert.is_true(observed.resource_not_disposed)
    assert.is_true(observed.cleanup_not_run)
    assert_sealed(function() builders[2]:on_cleanup(function() end) end)
    assert_sealed(function() builders[1]:use(function() end) end)
    ports:request_tick()
    assert.are.same(scheduler.calls, 1)
    root:detach()
    ports:request_tick()
    assert.are.same(scheduler.calls, 1)
  end)

  it("tick_builder_is_sealed_after_tick_error", function()
    local captured
    local owner
    local Root = Epoch.extend("Root", {
      auto_arm_tick_after_init = false,
      init = function(self)
        owner = self
        return function(tick_s)
          captured = tick_s
          error("tick-window-boom")
        end
      end,
    })
    local root = attach_root(Root.new())
    local ok, err = pcall(function() root:_tick() end)
    assert.is_false(ok)
    assert.is_true(SpokeException.is(root.fault))
    assert.is_truthy(tostring(err):find("tick-window-boom", 1, true))
    local attachments_before = #owner._attachments
    assert_sealed(function() captured:on_cleanup(function() end) end)
    assert_sealed(function() captured:use(function() end) end)
    assert_sealed(function() captured:call(Epoch.new("after-error")) end)
    assert_sealed(function() captured:export("k", 1) end)
    assert_sealed(function() captured:ports() end)
    assert.are.same(#owner._attachments, attachments_before)
    root:detach()
  end)

  it("nested_tick_window_blocks_outer_and_restores_outer_frame_after_pop", function()
    local scheduler = { calls = 0 }
    function scheduler:_schedule()
      self.calls = self.calls + 1
    end
    local ports
    local outer_builders = {}
    local inner_builder
    local outer_handle
    local blocked_in_inner = {}
    local blocked_after_inner_run = {}
    local restore_ok_before_pop
    local outer_mutate_ok_after_pop = {}
    local scheduler_calls_before_outer_pop
    local nested_once = true
    local root
    local Root = Epoch.extend("Root", {
      auto_arm_tick_after_init = false,
      init = function(_, s)
        ports = s:ports()
        return function(tick_s)
          outer_builders[#outer_builders + 1] = tick_s
          if not nested_once then
            return
          end
          nested_once = false
          outer_handle = root._frame_handle

          local ok = EpochFrame.run(root, "Tick", function(inner_s)
            inner_builder = inner_s
            blocked_in_inner.cleanup = pcall(function()
              tick_s:on_cleanup(function() end)
            end)
            blocked_in_inner.use = pcall(function()
              tick_s:use(function() end)
            end)
            blocked_in_inner.export = pcall(function()
              tick_s:export("inner-key", 1)
            end)
            blocked_in_inner.ports = pcall(function()
              tick_s:ports()
            end)
          end)
          assert.is_true(ok)
          blocked_after_inner_run.inner_cleanup = pcall(function()
            inner_builder:on_cleanup(function() end)
          end)
          blocked_after_inner_run.inner_export = pcall(function()
            inner_builder:export("k", 2)
          end)
          blocked_after_inner_run.outer_cleanup = pcall(function()
            tick_s:on_cleanup(function() end)
          end)
          restore_ok_before_pop = (root._frame_handle == outer_handle)

          SpokeRuntime.pop()
          outer_mutate_ok_after_pop.cleanup = pcall(function()
            tick_s:on_cleanup(function() end)
          end)
          outer_mutate_ok_after_pop.export = pcall(function()
            tick_s:export("after-inner", true)
          end)
          outer_mutate_ok_after_pop.use = pcall(function()
            tick_s:use(function() end)
          end)
          ports:request_tick()
          scheduler_calls_before_outer_pop = scheduler.calls
        end
      end,
    })
    root = attach_root(Root.new(), nil, scheduler)
    assert.are.same(scheduler.calls, 0)

    root:_tick()
    assert.is_false(blocked_in_inner.cleanup)
    assert.is_false(blocked_in_inner.use)
    assert.is_false(blocked_in_inner.export)
    assert.is_false(blocked_in_inner.ports)
    assert.is_false(blocked_after_inner_run.inner_cleanup)
    assert.is_false(blocked_after_inner_run.inner_export)
    assert.is_false(blocked_after_inner_run.outer_cleanup)
    assert.is_true(restore_ok_before_pop)
    assert.is_true(outer_mutate_ok_after_pop.cleanup)
    assert.is_true(outer_mutate_ok_after_pop.export)
    assert.is_true(outer_mutate_ok_after_pop.use)
    assert.are.same(scheduler_calls_before_outer_pop, 0)
    assert.are.same(scheduler.calls, 1)

    local outer_b = outer_builders[1]
    assert.is_false(rawequal(outer_b, inner_builder))
    assert_sealed(function() outer_b:on_cleanup(function() end) end)
    assert_sealed(function() outer_b:use(function() end) end)
    assert_sealed(function() inner_builder:on_cleanup(function() end) end)
    assert_sealed(function() inner_builder:call(Epoch.new("inner-child")) end)

    root:_tick()
    assert_sealed(function() outer_b:on_cleanup(function() end) end)
    ports:request_tick()
    assert.are.same(scheduler.calls, 2)
    root:detach()
  end)

  it("child_detach_lookup_error_is_reported_and_remaining_attachments_run", function()
    local events = {}
    local Child = Epoch.extend("Child", {
      init = function(_, s)
        s:on_cleanup(function()
          events[#events + 1] = "child-cleanup"
        end)
      end,
    })
    local child = Child.new()
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:on_cleanup(function()
          events[#events + 1] = "root-cleanup"
        end)
        s:call(child)
      end,
    })
    local captured = {}
    local previous_logger = Epoch._log_error
    Epoch._log_error = function(message, error_value)
      captured[#captured + 1] = { message = message, error_value = error_value }
    end
    local root = attach_root(Root.new())
    local child_mt = getmetatable(child)
    setmetatable(child, {
      __index = function(_, key)
        if key == "detach" then
          error("detach-lookup-boom")
        end
        return child_mt.__index[key]
      end,
    })
    local ok, err = pcall(function() root:detach() end)
    Epoch._log_error = previous_logger
    assert.is_true(ok, tostring(err))
    assert.is_true(root.is_detached)
    assert.are.same(events, { "root-cleanup" })
    assert.are.same(#captured, 1)
    assert.is_truthy(captured[1].message:find("Failed to cleanup child", 1, true))
    assert.is_truthy(tostring(captured[1].error_value):find("detach-lookup-boom", 1, true))
  end)

end)
