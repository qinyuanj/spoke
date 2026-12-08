-- Negative consumer type probe: every marked line MUST produce the expected diagnostic.
local spoke = require("common.packages.spoke.api")
local spoke_eggy = require("common.packages.spoke_eggy.api")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")

local count = spoke.State.new(10)
---@type string
local neg_now = count:now() -- EXPECT: assign-type-mismatch
count:set("not-a-number") -- EXPECT: param-type-mismatch
count:update(function(cur)
  ---@type string
  local neg_cur = cur -- EXPECT: assign-type-mismatch
  local _ = neg_cur
  return cur + 1
end)
count:subscribe(function(val)
  ---@type string
  local neg_sub = val -- EXPECT: assign-type-mismatch
  local _ = neg_sub
end)

-- Class vs instance confusion
spoke.State:set(123) -- EXPECT: undefined-field
local neg_inst_new = count.new(1) -- EXPECT: undefined-field

-- Runtime-accurate overload: 2-arg (string, fn) yields State<fun>, NOT State<string>
local ambig = spoke.State.new("hello", function(a, b) return a == b end)
---@type string
local neg_ambig = ambig:now() -- EXPECT: assign-type-mismatch

-- Typed Trigger<T>
---@type Spoke.Trigger<integer>
local damage = spoke.Trigger.new("damage")
damage:invoke("wrong") -- EXPECT: param-type-mismatch
damage:subscribe(function(v)
  ---@type string
  local neg_trig_val = v -- EXPECT: assign-type-mismatch
  local _ = neg_trig_val
end)

-- Contextual typing inside Effect.new + Memo<T> / Effect<T> / Dock:effect<T> inference
local tree = spoke.SpokeTree.spawn(spoke.Effect.new("Root", function(s)
  ---@type string
  local neg_d = s:d(count) -- EXPECT: assign-type-mismatch

  local doubled = s:memo(function(m)
    return m:d(count) * 2
  end)
  ---@type string
  local neg_memo = doubled:now() -- EXPECT: assign-type-mismatch

  local mirrored = s:effect(function()
    return count
  end)
  ---@type string
  local neg_eff = mirrored:now() -- EXPECT: assign-type-mismatch

  local dock = s:dock("d")
  local docked = dock:effect("k", function()
    return count
  end)
  ---@type string
  local neg_dock_eff = docked:now() -- EXPECT: assign-type-mismatch

  -- Encapsulation barriers on reactive & runtime public surfaces
  local neg_memo_priv = doubled._state -- EXPECT: undefined-field
  local neg_eff_priv = mirrored._output_state -- EXPECT: undefined-field
  local neg_dock_priv = dock._child_slots -- EXPECT: undefined-field
  local neg_eb_priv = s._s -- EXPECT: access-invisible

  local _ = { neg_d, neg_memo, neg_eff, neg_dock_eff, neg_memo_priv, neg_eff_priv, neg_dock_priv, neg_eb_priv }
end))

-- Private & runtime internal encapsulation barriers
local neg_priv = count._value -- EXPECT: undefined-field
local neg_trig_priv = damage._subs -- EXPECT: undefined-field
local neg_tree_attach = tree._attach -- EXPECT: undefined-field
local neg_tree_sched = tree._schedule -- EXPECT: undefined-field
local neg_tree_atts = tree._attachments -- EXPECT: undefined-field
local neg_tree_pending = tree._pending -- EXPECT: undefined-field

-- spoke_eggy consumer flow
---@type SpokeEggy.Unit
local fake_unit = {
  Name = "Panel",
  Destroying = {
    Connect = function(_, _fn)
      return { Disconnect = function() end }
    end,
  },
}
local beh = spoke_eggy.behaviour(fake_unit, function(s, self)
  ---@type integer
  local neg_alive = s:d(self.is_alive) -- EXPECT: assign-type-mismatch
  local _ = neg_alive
end)
local neg_beh_priv = beh._connection -- EXPECT: access-invisible
SpokeRuntime._reset_for_tests() -- EXPECT: access-invisible
beh:dispose()
tree:dispose()

local _ = { neg_now, neg_inst_new, neg_ambig, neg_priv, neg_trig_priv, neg_tree_attach, neg_tree_sched, neg_tree_atts, neg_tree_pending, neg_beh_priv }
