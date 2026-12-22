local Phase = require("common.packages.spoke.reactive.phase")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local State = require("common.packages.spoke.reactive.state")
local Trigger = require("common.packages.spoke.reactive.trigger")

local SEALED_TEXT = "sealed for further changes"

local function assert_wrapper_sealed(s, signal, trigger)
  local function check(fn)
    local ok, err = pcall(fn)
    assert.is_false(ok)
    assert.is_truthy(tostring(err):find(SEALED_TEXT, 1, true), tostring(err))
  end
  check(function() s:d(signal) end)
  check(function() s:on_cleanup(function() end) end)
  check(function() s:subscribe(trigger, function() end) end)
  check(function() s:call(nil) end)
end

describe("Phase", function()

  it("mounts_and_unmounts_on_bool_flip", function()
    local gate = State.new(false)
    local mounted = 0
    local cleaned = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function(s)
      mounted = mounted + 1
      s:on_cleanup(function()
        cleaned = cleaned + 1
      end)
    end))

    assert.are.same(mounted, 0, "Phase should not mount while gate=false")

    gate:set(true)
    assert.are.same(mounted, 1)
    assert.are.same(cleaned, 0)

    gate:set(false)
    assert.are.same(mounted, 1)
    assert.are.same(cleaned, 1)

    gate:set(true)
    assert.are.same(mounted, 2)
    assert.are.same(cleaned, 1)

    tree:dispose()
  end)

  it("mounts_on_spawn_when_gate_initially_true", function()
    local gate = State.new(true)
    local mounted = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      mounted = mounted + 1
    end))

    assert.are.same(mounted, 1)

    gate:set(false)
    assert.are.same(mounted, 1)

    gate:set(true)
    assert.are.same(mounted, 2)

    tree:dispose()
  end)

  it("reruns_while_mounted_when_additional_triggers_fire", function()
    local gate = State.new(true)
    local pulse = Trigger.new()
    local runs = 0
    local cleanups = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function(s)
      runs = runs + 1
      s:on_cleanup(function()
        cleanups = cleanups + 1
      end)
    end, pulse))

    assert.are.same(runs, 1)
    assert.are.same(cleanups, 0)

    pulse:invoke()
    assert.are.same(runs, 2)
    assert.are.same(cleanups, 1)

    pulse:invoke()
    assert.are.same(runs, 3)
    assert.are.same(cleanups, 2)

    tree:dispose()
  end)

  it("additional_triggers_do_not_mount_when_gate_is_false", function()
    local gate = State.new(false)
    local pulse = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      runs = runs + 1
    end, pulse))

    pulse:invoke()
    assert.are.same(runs, 0, "Triggers should not cause Phase block to run while gate=false")

    gate:set(true)
    assert.are.same(runs, 1)

    tree:dispose()
  end)

  it("dynamic_dependencies_are_removed_while_unmounted", function()
    local gate = State.new(false)
    local extra = State.new(0)
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function(s)
      runs = runs + 1
      if s:d(gate) then
        local _ = s:d(extra)
      end
    end))

    assert.are.same(runs, 0)

    gate:set(true)
    assert.are.same(runs, 1)

    extra:set(1)
    assert.are.same(runs, 2)

    gate:set(false)
    assert.are.same(runs, 2)

    extra:set(2)
    assert.are.same(runs, 2)

    gate:set(true)
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("named_and_unnamed_constructors", function()
    local gate = State.new(true)

    local named = Phase.new("named_phase", gate, function() end)
    assert.are.same(named.name, "named_phase")

    local unnamed = Phase.new(gate, function() end)
    assert.are.same(unnamed.name, "Phase")
  end)

  it("explicit_triggers_as_array", function()
    local gate = State.new(true)
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      runs = runs + 1
    end, { t1, t2 }))

    t1:invoke()
    assert.are.same(runs, 2)

    t2:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("explicit_triggers_as_varargs", function()
    local gate = State.new(true)
    local t1 = Trigger.new()
    local t2 = Trigger.new()
    local runs = 0

    local tree = SpokeTree.spawn(Phase.new("p", gate, function()
      runs = runs + 1
    end, t1, t2))

    t1:invoke()
    assert.are.same(runs, 2)

    t2:invoke()
    assert.are.same(runs, 3)

    tree:dispose()
  end)

  it("wrapper_builder_is_reused_across_mounts_and_rebound_each_run", function()
    local gate = State.new(true)
    local pulse = Trigger.new()
    local src = State.new(10)
    local builders = {}
    local seen = {}

    local phase = Phase.new(gate, function(s)
      builders[#builders + 1] = s
      seen[#seen + 1] = s:d(src)
      s:on_cleanup(function() end)
    end, pulse)
    local tree = SpokeTree.spawn(phase)

    assert.are.same(#builders, 1)
    pulse:invoke()
    assert.are.same(#builders, 2)
    assert.is_true(rawequal(builders[1], builders[2]))

    gate:set(false)
    assert_wrapper_sealed(builders[2], src, pulse)
    src:set(20)
    assert.are.same(#builders, 2, "unmounted Phase block must not run")

    gate:set(true)
    assert.are.same(#builders, 3)
    assert.is_true(rawequal(builders[1], builders[3]))
    assert.are.same(seen, { 10, 10, 20 })
    src:set(30)
    assert.are.same(seen, { 10, 10, 20, 30 })
    assert_wrapper_sealed(builders[3], src, pulse)

    tree:dispose()
    assert_wrapper_sealed(builders[1], src, pulse)
  end)

end)
