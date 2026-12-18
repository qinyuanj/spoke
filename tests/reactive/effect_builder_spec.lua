local Computation = require("common.packages.spoke.reactive.computation")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")
local LambdaEpoch = require("common.packages.spoke.runtime.lambda_epoch")
local Memo = require("common.packages.spoke.reactive.memo")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")

local MemoBuilder = EffectBuilder.MemoBuilder

-- Minimal Computation subclass driving an EffectBuilder, standing in for
-- Effect (ported later).
local TestEffect = Computation.extend("TestEffect", {
  constructor = function(self, block, triggers)
    Computation.constructor(self, triggers)
    self._block = block
  end,

  on_run = function(self, s)
    self._block(EffectBuilder.new(function(signal)
      self:_add_dynamic_trigger(signal)
    end, s))
  end,
})

-- Minimal Computation subclass driving a MemoBuilder, standing in for Memo.
local TestSelector = Computation.extend("TestSelector", {
  constructor = function(self, selector, triggers)
    Computation.constructor(self, triggers)
    self._selector = selector
  end,

  on_run = function(self, s)
    self.result = self._selector(MemoBuilder.new(function(signal)
      self:_add_dynamic_trigger(signal)
    end, s))
  end,
})

describe("EffectBuilder", function()

  it("d_returns_current_value_and_tracks", function()
    local state = State.new(42)
    local seen = {}

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      seen[#seen + 1] = s:d(state)
    end))

    state:set(43)

    assert.are.same(seen, { 42, 43 })
    tree:dispose()
  end)

  it("subscribe_owns_handle_for_the_current_run", function()
    local state = State.new(0)
    local trigger = Trigger.new()
    local calls = 0

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      local _ = s:d(state)
      s:subscribe(trigger, function()
        calls = calls + 1
      end)
    end))

    trigger:invoke()
    assert.are.same(calls, 1)

    -- Rerun: the previous run's subscription is disposed, a new one is owned.
    state:set(1)
    trigger:invoke()
    assert.are.same(calls, 2)
    tree:dispose()
  end)

  it("subscribe_nil_trigger_is_a_noop_handle", function()
    local calls = 0
    local handle

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      handle = s:subscribe(nil, function()
        calls = calls + 1
      end)
    end))

    assert.are.same(calls, 0)
    handle:dispose() -- safe to dispose
    tree:dispose()
  end)

  it("use_disposes_owned_resource_on_rerun", function()
    local state = State.new(0)
    local disposed = 0

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      local _ = s:d(state)
      s:use({
        dispose = function()
          disposed = disposed + 1
        end,
      })
    end))
    assert.are.same(disposed, 0)

    state:set(1)
    assert.are.same(disposed, 1)
    tree:dispose()
  end)

  it("call_attaches_child_rebuilt_with_rerun", function()
    local state = State.new(0)
    local child_ticks = 0

    local tree = SpokeTree.spawn(TestEffect.new("parent", function(s)
      local _ = s:d(state)
      s:call(LambdaEpoch.new(function()
        return function()
          child_ticks = child_ticks + 1
        end
      end))
    end))

    state:set(1)

    -- Each run attaches a fresh child that auto-arms and ticks once.
    assert.are.same(child_ticks, 2)
    tree:dispose()
  end)

  it("export_and_import_roundtrip_in_block", function()
    local imported

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      s:export("answer", 42)
      imported = s:import("answer")
    end))

    assert.are.same(imported, 42)
    tree:dispose()
  end)

  it("try_import_missing_returns_false_nil", function()
    local found, value = "unset", "unset"

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      found, value = s:try_import("missing")
    end))

    assert.is_false(found)
    assert.is_nil(value)
    tree:dispose()
  end)

  it("import_missing_raises_inside_block", function()
    local previous_log = SpokeError.log
    SpokeError.log = function() end
    local comp = TestEffect.new("e", function(s)
      local _ = s:import("missing")
    end)
    local tree = SpokeTree.spawn(comp)
    SpokeError.log = previous_log

    assert.is_not_nil(comp.fault)
    tree:dispose()
  end)

  it("log_forwards_to_default_logger", function()
    local previous_log = SpokeError.log
    local logged = {}
    SpokeError.log = function(message)
      logged[#logged + 1] = message
    end

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      s:log("hello from effect")
    end))
    SpokeError.log = previous_log

    -- #35: the log carries the tree trace and names the structural node.
    assert.are.same(#logged, 1)
    assert.is_truthy((logged[1]):find("hello from effect", 1, true))
    assert.is_truthy((logged[1]):find("Log: hello from effect", 1, true))
    assert.is_truthy((logged[1]):find("SpokeTree", 1, true))
    assert.is_truthy((logged[1]):find("<------------ Spoke Frame Trace ------------>", 1, true))
    assert.is_truthy((logged[1]):find("<------------ Spoke Tree Trace ------------>", 1, true))
    assert.is_truthy((logged[1]):find("0: Bootstrap", 1, true))
    tree:dispose()
  end)

  it("log_forwards_to_service_logger", function()
    local captured = {}
    local logger = {
      log = function(_, text)
        captured[#captured + 1] = text
      end,
    }

    local tree = SpokeTree.spawn("Logged", TestEffect.new("e", function(s)
      s:log("svc log")
    end), { logger = logger })

    assert.are.same(#captured, 1)
    assert.is_truthy((captured[1]):find("<------------ Spoke Frame Trace ------------>", 1, true))
    assert.is_truthy((captured[1]):find("<------------ Spoke Tree Trace ------------>", 1, true))
    assert.is_truthy((captured[1]):find("Log: svc log", 1, true))
    tree:dispose()
  end)

  it("log_swallows_errors_from_both_logger_paths", function()
    local previous_log = SpokeError.log

    local service_ok, service_tree = pcall(SpokeTree.spawn, "Logged",
      TestEffect.new("e", function(s)
        s:log("svc boom")
      end), {
        logger = {
          log = function()
            error("service-logger-boom")
          end,
        },
      })
    SpokeError.log = previous_log
    assert.is_true(service_ok)
    assert.is_not_nil(service_tree)
    assert.is_nil(service_tree.fault)
    service_tree:dispose()

    SpokeError.log = function()
      error("default-logger-boom")
    end
    local default_ok, default_tree = pcall(SpokeTree.spawn, TestEffect.new("e", function(s)
      s:log("default boom")
    end))
    SpokeError.log = previous_log
    assert.is_true(default_ok)
    assert.is_not_nil(default_tree)
    assert.is_nil(default_tree.fault)
    default_tree:dispose()
  end)

-- #35: s:log mounts a LambdaEpoch child so the log is a visible structural
-- node, and the child is rolled back with its owning tick.
  it("log_mounts_structural_child_cleaned_up_on_rerun", function()
    local state = State.new(0)
    local SpokeIntrospect = require("common.packages.spoke.runtime.spoke_introspect")
    local captured

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      local _ = s:d(state)
      local child = s:call(LambdaEpoch.new("anchor", function()
        return nil
      end))
      s:log("tick log")
      captured = SpokeIntrospect.get_children(SpokeIntrospect.get_parent(child))
    end))

    assert.are.same(#captured, 2)
    assert.are.same(captured[2].name, "Log: tick log")

    state:set(1)
    local after_rerun = SpokeIntrospect.get_children(SpokeIntrospect.get_parent(captured[1]))
    assert.are.same(#after_rerun, 2, "tick-time log child remains exactly one after rerun")
    assert.are.same(after_rerun[1].name, "anchor")
    assert.are.same(after_rerun[2].name, "Log: tick log")

    tree:dispose()
  end)

  it("builder_is_sealed_outside_the_block", function()
    local captured
    local state = State.new(0)

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      captured = s
    end))

    assert.has_error(function()
      captured:on_cleanup(function() end)
    end)
    assert.has_error(function()
      captured:d(state)
    end)
    assert.has_error(function()
      captured:subscribe(Trigger.new(), function() end)
    end)
    tree:dispose()
  end)

  it("dock_returns_dock_callable_after_window", function()
    local dock

    local tree = SpokeTree.spawn_manual(TestEffect.new("e", function(s)
      dock = s:dock()
    end))
    tree:flush()

    local log = {}
    local child = LambdaEpoch.new(function(s)
      log[#log + 1] = "init"
      s:on_cleanup(function()
        log[#log + 1] = "cleanup"
      end)
      return function()
        log[#log + 1] = "tick"
      end
    end)
    dock:call("k", child)
    assert.are.same(log, { "init" })
    tree:tick()
    assert.are.same(log, { "init", "tick" })

    tree:dispose()
    assert.are.same(log, { "init", "tick", "cleanup" })
  end)

  it("reaction_skips_initial_run_and_reruns_on_dependency_change", function()
    local state = State.new(1)
    local seen = {}

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      s:reaction("watcher", function(rs)
        local value = rs:d(state)
        seen[#seen + 1] = "run:" .. value
        rs:on_cleanup(function()
          seen[#seen + 1] = "cleanup:" .. value
        end)
      end, state)
    end))

    assert.are.same({}, seen)

    state:set(2)
    assert.are.same({ "run:2" }, seen)

    state:set(3)
    assert.are.same({ "run:2", "cleanup:2", "run:3" }, seen)

    tree:dispose()
    assert.are.same({ "run:2", "cleanup:2", "run:3", "cleanup:3" }, seen)
  end)

  it("phase_mounts_and_unmounts_block_with_condition", function()
    local active = State.new(false)
    local events = {}

    local tree = SpokeTree.spawn(TestEffect.new("e", function(s)
      s:phase("panel", active, function(ps)
        events[#events + 1] = "mount"
        ps:on_cleanup(function()
          events[#events + 1] = "unmount"
        end)
      end)
    end))

    assert.are.same({}, events)

    active:set(true)
    assert.are.same({ "mount" }, events)

    active:set(false)
    assert.are.same({ "mount", "unmount" }, events)

    tree:dispose()
  end)

end)

describe("MemoBuilder", function()

  it("surface_is_d_and_on_cleanup_only", function()
    assert.are.same(type(MemoBuilder.d), "function")
    assert.are.same(type(MemoBuilder.on_cleanup), "function")
    assert.is_nil(MemoBuilder.use)
    assert.is_nil(MemoBuilder.call)
    assert.is_nil(MemoBuilder.subscribe)
    assert.is_nil(MemoBuilder.export)
    assert.is_nil(MemoBuilder.import)
    assert.is_nil(MemoBuilder.memo)
    assert.is_nil(MemoBuilder.effect)
    assert.is_nil(MemoBuilder.dock)

    local captured
    local memo = Memo.new(function(s)
      captured = s
      return nil
    end)
    local tree = SpokeTree.spawn(memo)
    for _, method in ipairs({ "try_import", "reaction", "phase", "log" }) do
      assert.has_error(function()
        captured[method](captured)
      end, nil, method .. " must stay outside the Memo selector surface")
    end
    tree:dispose()
  end)

  it("d_tracks_and_selector_reruns", function()
    local state = State.new(2)
    local comp = TestSelector.new(function(s)
      return s:d(state) * 10
    end)
    local tree = SpokeTree.spawn(comp)
    assert.are.same(comp.result, 20)

    state:set(3)
    assert.are.same(comp.result, 30)
    tree:dispose()
  end)

  it("on_cleanup_runs_before_recomputation", function()
    local state = State.new(0)
    local log = {}

    local comp = TestSelector.new(function(s)
      local v = s:d(state)
      log[#log + 1] = "run:" .. v
      s:on_cleanup(function()
        log[#log + 1] = "cleanup:" .. v
      end)
      return v
    end)
    local tree = SpokeTree.spawn(comp)

    state:set(1)

    assert.are.same(log, { "run:0", "cleanup:0", "run:1" })
    tree:dispose()
  end)

  it("builder_is_sealed_outside_the_block", function()
    local captured
    local state = State.new(0)

    local comp = TestSelector.new(function(s)
      captured = s
      return 0
    end)
    local tree = SpokeTree.spawn(comp)

    assert.has_error(function()
      captured:d(state)
    end)
    assert.has_error(function()
      captured:on_cleanup(function() end)
    end)
    tree:dispose()
  end)

end)
