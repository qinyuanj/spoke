local Dock = require("common.packages.spoke.runtime.dock")
local Epoch = require("common.packages.spoke.runtime.epoch")
local LambdaEpoch = require("common.packages.spoke.runtime.lambda_epoch")
local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local SpokeIntrospect = require("common.packages.spoke.runtime.spoke_introspect")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")

describe("SpokeIntrospect", function()

  it("empty_inputs_render_empty_marker", function()
    assert.are.same(SpokeIntrospect.stack_trace({}), "(empty)")
    assert.are.same(SpokeIntrospect.frame_trace({}), "(empty)")
    assert.are.same(SpokeIntrospect.tree_trace({}), "(empty)")
    assert.are.same(SpokeIntrospect.tree_trace(nil), "(empty)")
  end)

  it("stack_trace_renders_numbered_frame_lines", function()
    local CounterEpoch = Epoch.extend("CounterEpoch")
    local base = Epoch.new("A")
    local counter = CounterEpoch.new("C")

    local trace = SpokeIntrospect.stack_trace({
      { epoch = base, type = "Init" },
      { epoch = counter, type = "Tick" },
    })

    assert.are.same(
      trace,
      "0: Init A <Epoch>\n1: Tick C <CounterEpoch>")

    local null_trace = SpokeIntrospect.stack_trace({
      { type = "Tick" },
    })
    assert.are.same(null_trace, "0: Tick <null> <<unknown>>")
  end)

  it("stack_trace_right_aligns_indices", function()
    local frames = {}
    for i = 1, 10 do
      frames[i] = { epoch = Epoch.new("E" .. i), type = "Init" }
    end

    local trace = SpokeIntrospect.stack_trace(frames)
    local lines = {}
    for line in (trace .. "\n"):gmatch("(.-)\n") do
      lines[#lines + 1] = line
    end

    assert.are.same(#lines, 10)
    -- width is the digit count of #frames (2): index 0 renders as " 0:",
    -- index 1 as " 1:", and so on.
    assert.are.same(string.sub(lines[1], 1, 3), " 0:")
    assert.are.same(string.sub(lines[2], 1, 3), " 1:")
    assert.are.same(string.sub(lines[10], 1, 3), " 9:")
  end)

  it("stack_trace_marks_faulted_epochs", function()
    local epoch = Epoch.new("F")
    epoch.fault = { cause = "stack-boom" }

    local trace = SpokeIntrospect.stack_trace({
      { epoch = epoch, type = "Tick" },
    })

    assert.is_truthy((trace):find("[Faulted: stack-boom]", 1, true))
  end)

  it("tree_trace_renders_headers_and_indented_tree", function()
    local captured
    local Root = Epoch.extend("Root", {
      init = function(self, s)
        s:call(LambdaEpoch.new("Child", function()
          return nil
        end))
        return function()
          captured = SpokeIntrospect.tree_trace(SpokeRuntime.snapshot_frames())
        end
      end,
    })

    local tree = SpokeTree.spawn("SpokeTree", Root.new("Root"))
    assert.is_not_nil(captured)

    assert.is_truthy((captured):find("<------------ Spoke Frame Trace ------------>", 1, true))
    assert.is_truthy((captured):find("<------------ Spoke Tree Trace ------------>", 1, true))
    assert.is_truthy((captured):find("|--(0,1)-SpokeTree", 1, true))
    assert.is_truthy((captured):find("    |--(2)-Root", 1, true))
    assert.is_truthy((captured):find("        |--Child", 1, true))
    tree:dispose()
  end)


  it("tree_trace_marks_faulted_epochs_and_exception_string_has_tree_section", function()
    local previous_log = SpokeError.log
    SpokeError.log = function() end
    local Root = Epoch.extend("FaultyRoot", {
      init = function()
        return function()
          error("introspect-boom")
        end
      end,
    })

    local tree = SpokeTree.spawn("T", Root.new("Root"))
    SpokeError.log = previous_log

    assert.is_not_nil(tree.fault)
    local trace = SpokeIntrospect.tree_trace(tree.fault.stack_snapshot)
    assert.is_truthy((trace):find("[Faulted: ", 1, true))
    assert.is_truthy((trace):find("introspect-boom", 1, true))
    assert.is_truthy((tostring(tree.fault)):find("<------------ Spoke Tree Trace ------------>", 1, true))
    assert.is_truthy((tostring(tree.fault)):find("introspect-boom", 1, true))
    tree:dispose()
  end)

  it("tree_trace_truncates_when_tree_has_more_than_50_nodes", function()
    local root
    local Root = Epoch.extend("WideRoot", {
      init = function(self, s)
        root = self
        for i = 1, 52 do
          s:call(LambdaEpoch.new("C" .. i, function()
            return nil
          end))
        end
        return nil
      end,
    })

    local tree = SpokeTree.spawn("T", Root.new("Root"))
    local trace = SpokeIntrospect.tree_trace({ { epoch = root, type = "Init" } })

    -- The topmost root is the SpokeTree, so the count is tree + root + 52
    -- children = 54, and no child dump lines are rendered.
    assert.is_truthy((trace):find("(tree too large to display - 54 nodes)", 1, true))
    assert.is_falsy((trace):find("|--C52", 1, true))
    tree:dispose()
  end)

  it("get_children_and_get_parent_delegate_to_epoch_hooks", function()
    local dock
    local tree = SpokeTree.spawn(LambdaEpoch.new(function(s)
      dock = s:call(Dock.new())
      return nil
    end))
    local child = LambdaEpoch.new("docked", function()
      return nil
    end)
    dock:call("k", child)

    local children = SpokeIntrospect.get_children(dock)
    assert.are.same(#children, 1)
    assert.are.same(children[1], child)
    assert.are.same(SpokeIntrospect.get_parent(child), dock)

    tree:dispose()
  end)

  it("get_children_and_tree_trace_omit_detached_children", function()
    local parent
    local child_a = LambdaEpoch.new("Alive", function()
      return nil
    end)
    local child_b = LambdaEpoch.new("Detached", function()
      return nil
    end)
    local Root = Epoch.extend("Root", {
      init = function(self, s)
        parent = self
        s:call(child_a)
        s:call(child_b)
        return nil
      end,
    })

    local tree = SpokeTree.spawn("T", Root.new("Root"))
    child_b:detach()

    local children = SpokeIntrospect.get_children(parent)
    assert.are.same(#children, 1)
    assert.are.same(children[1], child_a)

    local trace = SpokeIntrospect.tree_trace({ { epoch = parent, type = "Init" } })
    assert.is_truthy(trace:find("Alive", 1, true))
    assert.is_falsy(trace:find("Detached", 1, true))

    tree:dispose()
  end)

end)
