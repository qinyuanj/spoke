local Dock = require("common.packages.spoke.runtime.dock")
local LambdaEpoch = require("common.packages.spoke.runtime.lambda_epoch")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")

describe("Dock", function()

  it("call_attaches_epoch", function()
    local attached = false
    local ticked = false
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      attached = true
      return function()
        ticked = true
      end
    end))

    assert.is_true(attached)
    assert.is_false(ticked)

    tree:flush()
    assert.is_true(ticked)
  end)

  it("call_rejects_non_epoch", function()
    local dock
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    local err = assert.has_error(function()
      dock:call("k", {})
    end)
    assert.is_truthy(tostring(err):find("Dock:call expects an Epoch", 1, true), tostring(err))
    local err = assert.has_error(function()
      dock:call("k", { _attach = "not a function" })
    end)
    assert.is_truthy(tostring(err):find("Dock:call expects an Epoch", 1, true), tostring(err))

    tree:dispose()
  end)

  it("call_rejects_already_attached_epoch", function()
    local epoch = LambdaEpoch.new(function(s)
      return nil
    end)
    local dock
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", epoch)
    local err = assert.has_error(function()
      dock:call("m", epoch)
    end)
    assert.is_truthy(tostring(err):find("Dock:call expects an unattached Epoch", 1, true), tostring(err))

    tree:dispose()
  end)

  it("call_children_tick_in_attach_order", function()
    local ticked = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("x", LambdaEpoch.new(function(s)
      return function()
        ticked[#ticked + 1] = "x"
      end
    end))
    dock:call("a", LambdaEpoch.new(function(s)
      return function()
        ticked[#ticked + 1] = "a"
      end
    end))
    dock:call("m", LambdaEpoch.new(function(s)
      return function()
        ticked[#ticked + 1] = "m"
      end
    end))

    tree:flush()

    assert.are.same(ticked, { "x", "a", "m" })
  end)

  it("call_on_existing_key_first_detaches_old_child", function()
    local log = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        log[#log + 1] = "first-cleanup"
      end)
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      log[#log + 1] = "second-attached"
      return nil
    end))

    assert.are.same(log, { "first-cleanup", "second-attached" })
  end)

  it("drop_non_string_key_throws", function()
    local dock
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    local err = assert.has_error(function()
      dock:drop({})
    end)
    assert.is_truthy(tostring(err):find("Dock keys must be non-empty strings", 1, true), tostring(err))
    assert.has_error(function()
      dock:drop(1)
    end)

    tree:dispose()
  end)

  it("drop_nil_is_no_op_and_child_stays_attached", function()
    local cleaned = false
    local dock
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        cleaned = true
      end)
      return nil
    end))

    assert.is_nil(dock:drop(nil))
    assert.is_false(cleaned, "drop(nil) must not detach an existing child")

    dock:drop("k")
    assert.is_true(cleaned, "the child remains attached and can be dropped later")

    tree:dispose()
  end)

  it("drop_missing_or_empty_key_is_no_op", function()
    local cleaned = false
    local dock
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        cleaned = true
      end)
      return nil
    end))

    assert.is_nil(dock:drop("missing"))
    assert.is_nil(dock:drop(""))
    assert.is_false(cleaned, "missing/empty-string drops must leave the child attached")

    tree:dispose()
  end)

  it("drop_detaches_child_and_runs_cleanup", function()
    local cleaned = false
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        cleaned = true
      end)
      return nil
    end))

    dock:drop("k")
    assert.is_true(cleaned)
  end)

  it("drop_self_during_attach_runs_cleanup_and_does_not_tick", function()
    local log = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      dock:drop("k")
      s:on_cleanup(function()
        log[#log + 1] = "cleanup"
      end)
      return function()
        log[#log + 1] = "tick"
      end
    end))

    tree:flush()

    assert.is_nil(tree.fault)
    assert.are.same(log, { "cleanup" })
  end)

  it("call_same_key_during_own_attach_replaces_self", function()
    local log = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        log[#log + 1] = "old-cleanup"
      end)
      dock:call("k", LambdaEpoch.new(function(s)
        log[#log + 1] = "new-attached"
        return function()
          log[#log + 1] = "new-tick"
        end
      end))
      return function()
        log[#log + 1] = "old-tick"
      end
    end))

    tree:flush()

    assert.are.same(log, { "new-attached", "old-cleanup", "new-tick" })
    assert.is_nil(tree.fault)
  end)

  it("call_under_heavy_churn_children_still_tick_in_attach_order", function()
    local dock
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    for round = 0, 199 do
      local ticked = {}
      for k = 0, 3 do
        local stamp = round * 4 + k
        dock:call(tostring(k), LambdaEpoch.new(function(s)
          return function()
            ticked[#ticked + 1] = stamp
          end
        end))
      end
      tree:flush()
      local expected = {}
      for k = 0, 3 do
        expected[#expected + 1] = round * 4 + k
      end
      assert.are.same(ticked, expected)
    end
  end)

  it("call_under_heavy_churn_descendants_still_tick_in_tree_coord_order", function()
    local ticked = {}
    local ports = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    for c = 0, 2 do
      local name = "c" .. c
      dock:call(name, LambdaEpoch.new(function(s)
        s:call(LambdaEpoch.new(function(inner_s)
          ports[name .. "-inner"] = inner_s:ports()
          return function()
            ticked[#ticked + 1] = name .. "-inner"
          end
        end))
        ports[name] = s:ports()
        return function()
          ticked[#ticked + 1] = name
        end
      end))
    end
    tree:flush()

    for i = 0, 599 do
      dock:call("churn", LambdaEpoch.new(function(s)
        return nil
      end))
    end
    dock:drop("churn")
    tree:flush()

    ticked = {}
    for _, key in ipairs({ "c1", "c2-inner", "c0", "c1-inner", "c2", "c0-inner" }) do
      ports[key]:request_tick()
    end
    tree:flush()

    assert.are.same(ticked, { "c0-inner", "c0", "c1-inner", "c1", "c2-inner", "c2" })
  end)

  it("nested_dock_children_keep_correct_order_after_outer_dock_sweeps", function()
    local outer
    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      outer = s:call(Dock.new())
      return nil
    end))

    for i = 0, 249 do
      outer:call("filler" .. i, LambdaEpoch.new(function(s)
        return nil
      end))
    end

    local inner
    outer:call("innerHost", LambdaEpoch.new(function(s)
      inner = s:call(Dock.new())
      return nil
    end))
    local inner_child = inner:call("c", LambdaEpoch.new(function(s)
      return nil
    end))
    local neighbour = outer:call("neighbour", LambdaEpoch.new(function(s)
      return nil
    end))

    assert.is_true(inner_child:compare_to(neighbour) < 0)

    for i = 0, 5 do
      outer:call("extra" .. i, LambdaEpoch.new(function(s)
        return nil
      end))
    end
    for i = 0, 249 do
      outer:drop("filler" .. i)
    end
    for i = 0, 5 do
      outer:drop("extra" .. i)
    end

    outer:call("trigger", LambdaEpoch.new(function(s)
      return nil
    end))

    assert.is_true(inner_child:compare_to(neighbour) < 0)
  end)

  it("dock_cleanup_detaches_children_in_reverse_attach_order", function()
    local log = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("x", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        log[#log + 1] = "x"
      end)
      return nil
    end))
    dock:call("a", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        log[#log + 1] = "a"
      end)
      return nil
    end))
    dock:call("m", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        log[#log + 1] = "m"
      end)
      return nil
    end))

    tree:dispose()

    assert.are.same(log, { "m", "a", "x" })
  end)

  it("call_while_detaching_throws", function()
    local caught = nil

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      local dock = s:call(Dock.new())
      dock:call("k", LambdaEpoch.new(function(s)
        s:on_cleanup(function()
          local ok, err = pcall(function()
            dock:call("late", LambdaEpoch.new(function(s)
              return nil
            end))
          end)
          caught = not ok and err
        end)
        return nil
      end))
      return nil
    end))

    tree:dispose()

    assert.is_not_nil(caught)
  end)

  it("call_child_init_throws_leaves_runtime_stack_balanced", function()
    local log = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    local ok = pcall(function()
      dock:call("k", LambdaEpoch.new(function(s)
        s:on_cleanup(function()
          log[#log + 1] = "partial-cleanup"
        end)
        error("boom")
      end))
    end)

    assert.is_false(ok)
    assert.are.same(#SpokeRuntime.frames, 0)

    dock:call("k", LambdaEpoch.new(function(s)
      log[#log + 1] = "replacement-attached"
      return function()
        log[#log + 1] = "replacement-tick"
      end
    end))
    tree:flush()

    assert.are.same(log, { "partial-cleanup", "replacement-attached", "replacement-tick" })
    assert.is_nil(tree.fault)
  end)

-- #33: refreshing a nested dock's coords must compact its child slots
-- (upstream Compact(reindexAll: true)); otherwise holey slot lists leave
-- child coords unpackable (INVALID) after the parent dock reindexes it.
  it("refresh_coords_compacts_nested_dock_children", function()
    local inner
    local outer

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      outer = s:call(Dock.new())
      return nil
    end))

    outer:call("filler", LambdaEpoch.new(function() end))
    outer:call("innerHost", LambdaEpoch.new(function(s)
      inner = s:call(Dock.new())
      return nil
    end))

    -- Inner: fill 300 slots, drop the first 100 (holes), so the live child
    -- lands past the packable index (MAX_INDEX = 255) and cannot re-pack.
    for i = 1, 300 do
      inner:call("fill" .. i, LambdaEpoch.new(function() end))
    end
    for i = 1, 100 do
      inner:drop("fill" .. i)
    end
    local inner_child = inner:call("c", LambdaEpoch.new(function() end))
    assert.is_false(inner_child._coords:is_valid(),
      "child coord should overflow at slot 300")

    -- Outer: hole at slot 0 (dropped filler) so the compaction must move the
    -- inner dock; long holey list makes the next call auto-compact, which
    -- reindexes the inner dock and (via #33) re-packs its children.
    outer:drop("filler")
    for i = 2, 301 do
      outer:call("fill" .. i, LambdaEpoch.new(function() end))
    end
    for i = 2, 201 do
      outer:drop("fill" .. i)
    end
    local trigger = outer:call("trigger", LambdaEpoch.new(function() end))

    assert.is_true(inner_child._coords:is_valid(),
      "inner child coords must be packable again after compaction")
    assert.is_true(inner_child:compare_to(trigger) < 0,
      "relative order preserved after compaction")

    tree:dispose()
  end)

-- #37: DockExtensions port — keyed effects with EffectBuilder-style argument
-- shapes, key reuse replacing the previous effect, triggers passing through,
-- and child effects cleaned up when the dock detaches.
  it("effect_reuse_detaches_previous_and_triggers_pass_through", function()
    local state = State.new(0)
    local trigger = Trigger.new()
    local runs = 0
    local cleanups = 0
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:effect("k", function(s2)
      runs = runs + 1
      local _ = s2:d(state)
      s2:on_cleanup(function()
        cleanups = cleanups + 1
      end)
    end, trigger)

    tree:flush()
    assert.are.same(runs, 1)

    trigger:invoke()
    tree:flush()
    assert.are.same(runs, 2, "static trigger passes through to the effect")
    assert.are.same(cleanups, 1, "rerun rollback cleaned the tick attachments")

    dock:effect("k", function(s2)
      local _ = s2:d(state)
    end)
    assert.are.same(cleanups, 2, "reusing the key detaches the old effect")

    state:set(1)
    tree:flush()
    assert.are.same(runs, 2, "old effect no longer reruns")

    tree:dispose()
  end)

  it("effect_named_form_and_dock_detach_cleanup", function()
    local cleanups = 0
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:effect("k", "named", function(s2)
      s2:on_cleanup(function()
        cleanups = cleanups + 1
      end)
    end)

    tree:flush()
    assert.are.same(cleanups, 0)

    tree:dispose()
    assert.are.same(cleanups, 1, "dock detach cleans up its child effects")
  end)

  it("reentrant_drop_from_child_cleanup_is_safe_and_idempotent", function()
    local cleanups = 0
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        cleanups = cleanups + 1
        dock:drop("k")
      end)
      return nil
    end))

    dock:drop("k")
    assert.are.same(cleanups, 1)

    tree:dispose()
  end)

  it("reentrant_call_same_key_from_child_cleanup_keeps_replacement_live", function()
    local log = {}
    local dock

    local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))

    dock:call("k", LambdaEpoch.new(function(s)
      s:on_cleanup(function()
        log[#log + 1] = "first-cleanup"
        dock:call("k", LambdaEpoch.new(function(s2)
          log[#log + 1] = "replacement-init"
          s2:on_cleanup(function()
            log[#log + 1] = "replacement-cleanup"
          end)
          return nil
        end))
      end)
      return nil
    end))

    dock:drop("k")
    assert.are.same(log, { "first-cleanup", "replacement-init" })

    dock:drop("k")
    assert.are.same(log, { "first-cleanup", "replacement-init", "replacement-cleanup" })

    tree:dispose()
  end)

  describe("overflow warning", function()
    local function new_logger()
      local logger = { messages = {} }
      function logger:log(message)
        self.messages[#self.messages + 1] = message
      end
      return logger
    end

    local function with_captured_default_log(run)
      local previous = SpokeError.log
      local messages = {}
      SpokeError.log = function(message)
        messages[#messages + 1] = tostring(message)
      end
      local ok, err = pcall(run, messages)
      SpokeError.log = previous
      assert.is_true(ok, tostring(err))
      return messages
    end

    it("does_not_warn_at_255_or_256_warns_once_at_257_and_keeps_400_in_order", function()
      local logger = new_logger()
      local ticked = {}
      local dock
      local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        dock = s:call(Dock.new("WideDock"))
        return nil
      end), { logger = logger })

      for i = 1, 400 do
        local index = i
        dock:call("k" .. i, LambdaEpoch.new(function()
          return function()
            ticked[#ticked + 1] = index
          end
        end))
        if i <= 256 then
          assert.are.equal(0, #logger.messages)
        elseif i == 257 then
          assert.are.equal(1, #logger.messages)
          assert.is_truthy(logger.messages[1]:find("WideDock", 1, true))
          assert.is_truthy(logger.messages[1]:find("257", 1, true))
        end
      end
      assert.are.equal(1, #logger.messages)
      tree:flush()
      assert.is_nil(tree.fault)
      assert.are.equal(400, #ticked)
      for i = 1, 400 do
        assert.are.equal(i, ticked[i])
      end
      tree:dispose()
    end)

    it("uses_nearest_scope_logger_over_service_logger", function()
      local outer_logger = new_logger()
      local custom_logger = new_logger()
      local inner_dock, root_dock
      local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        root_dock = s:call(Dock.new("RootDock"))
        s:call(LambdaEpoch.new(function(s2)
          s2:export("logger", custom_logger)
          inner_dock = s2:call(Dock.new("ScopedDock"))
          return nil
        end))
        return nil
      end), { logger = outer_logger })

      for i = 1, 257 do
        inner_dock:call("k" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, #custom_logger.messages)
      assert.is_truthy(custom_logger.messages[1]:find("ScopedDock", 1, true))
      assert.are.equal(0, #outer_logger.messages)

      for i = 1, 257 do
        root_dock:call("k" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, #outer_logger.messages)
      assert.is_truthy(outer_logger.messages[1]:find("RootDock", 1, true))
      tree:dispose()
    end)

    it("attaches the overflowing child before the logger can drop it", function()
      local dock = Dock.new("WideDock")
      local cleanups = 0
      local tree = SpokeTree.spawn_manual(dock, {
        logger = { log = function() dock:drop("overflow") end },
      })
      for i = 1, 256 do
        dock:call("k" .. i, LambdaEpoch.new(function() end))
      end
      local child = dock:call("overflow", LambdaEpoch.new(function(s)
        s:on_cleanup(function() cleanups = cleanups + 1 end)
      end))
      assert.is_true(child.is_detached)
      assert.are.equal(1, cleanups)
      tree:dispose()
      assert.are.equal(1, cleanups)
    end)

    it("falls_back_to_default_logger_when_missing_logger_or_log_method", function()
      local no_logger_tree_dock
      local tree_no_logger = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        no_logger_tree_dock = s:call(Dock.new("NoServiceDock"))
        return nil
      end))
      local messages1 = with_captured_default_log(function()
        for i = 1, 257 do
          no_logger_tree_dock:call("k" .. i, LambdaEpoch.new(function() end))
        end
      end)
      assert.are.equal(1, #messages1)
      assert.is_truthy(messages1[1]:find("NoServiceDock", 1, true))
      assert.is_truthy(messages1[1]:find("257", 1, true))
      tree_no_logger:dispose()

      local error_only_calls = {}
      local scoped_dock
      local tree_error_only = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        s:call(LambdaEpoch.new(function(s2)
          s2:export("logger", {
            error = function(_, msg)
              error_only_calls[#error_only_calls + 1] = msg
            end,
          })
          scoped_dock = s2:call(Dock.new("ErrorOnlyDock"))
          return nil
        end))
        return nil
      end), { logger = { error = function() end } })
      local messages2 = with_captured_default_log(function()
        for i = 1, 257 do
          scoped_dock:call("k" .. i, LambdaEpoch.new(function() end))
        end
      end)
      assert.are.equal(0, #error_only_calls)
      assert.are.equal(1, #messages2)
      assert.is_truthy(messages2[1]:find("ErrorOnlyDock", 1, true))
      assert.is_nil(tree_error_only.fault)
      tree_error_only:dispose()
    end)

    it("survives_throwing_logger_log_and_throwing_default_logger", function()
      local attempts = 0
      local dock
      local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        dock = s:call(Dock.new("ThrowingLoggerDock"))
        return nil
      end), {
        logger = {
          log = function()
            attempts = attempts + 1
            error("logger-boom")
          end,
        },
      })
      for i = 1, 260 do
        dock:call("k" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, attempts)
      assert.is_nil(tree.fault)
      tree:flush()
      assert.is_nil(tree.fault)
      tree:dispose()

      local default_dock
      local default_tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        default_dock = s:call(Dock.new("ThrowingDefaultDock"))
        return nil
      end))
      local previous = SpokeError.log
      SpokeError.log = function()
        error("default-logger-boom")
      end
      local ok, err = pcall(function()
        for i = 1, 257 do
          default_dock:call("k" .. i, LambdaEpoch.new(function() end))
        end
      end)
      SpokeError.log = previous
      assert.is_true(ok, tostring(err))
      assert.is_nil(default_tree.fault)
      default_tree:dispose()
    end)

    it("rearms_after_compact_and_warns_again_past_256", function()
      local logger = new_logger()
      local dock
      local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        dock = s:call(Dock.new("CompactDock"))
        return nil
      end), { logger = logger })

      for i = 1, 257 do
        dock:call("k" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, #logger.messages)

      -- 130 tombstones leave 127 live; next append auto-compacts to 128 slots.
      for i = 1, 130 do
        dock:drop("k" .. i)
      end
      dock:call("after-compact", LambdaEpoch.new(function() end))
      for i = 1, 100 do
        dock:call("r" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, #logger.messages)

      for i = 101, 129 do
        dock:call("r" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(2, #logger.messages)
      assert.is_truthy(logger.messages[2]:find("CompactDock", 1, true))
      tree:dispose()
    end)

    it("rearms_after_all_drop_truncation", function()
      local logger = new_logger()
      local dock
      local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        dock = s:call(Dock.new("DropAllDock"))
        return nil
      end), { logger = logger })

      for i = 1, 257 do
        dock:call("k" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, #logger.messages)

      for i = 1, 257 do
        dock:drop("k" .. i)
      end
      for i = 1, 256 do
        dock:call("n" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, #logger.messages)

      dock:call("n257", LambdaEpoch.new(function() end))
      assert.are.equal(2, #logger.messages)
      assert.is_truthy(logger.messages[2]:find("DropAllDock", 1, true))
      tree:dispose()
    end)

    it("rearms_when_compacted_slot_total_is_exactly_256", function()
      local logger = new_logger()
      local dock
      local tree = SpokeTree.spawn_manual(LambdaEpoch.new(function(s)
        dock = s:call(Dock.new("BoundaryDock"))
        return nil
      end), { logger = logger })

      for i = 1, 300 do
        dock:call("k" .. i, LambdaEpoch.new(function() end))
      end
      assert.are.equal(1, #logger.messages)
      for i = 1, 44 do
        dock:drop("k" .. i)
      end
      dock:_refresh_coords()
      assert.are.equal(256, #dock._child_slots)

      dock:call("k300b", LambdaEpoch.new(function() end))
      assert.are.equal(2, #logger.messages)
      tree:dispose()
    end)
  end)

end)
