-- Negative consumer type probe: every marked line MUST produce the expected diagnostic.
local spoke = require("common.packages.spoke.api")
local spoke_eggy = require("common.packages.spoke_eggy.api")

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

  local _ = { neg_d, neg_memo, neg_eff, neg_dock_eff }
end))

-- Private field encapsulation (not exposed on Spoke.State<T>)
local neg_priv = count._value -- EXPECT: undefined-field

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
beh:dispose()
tree:dispose()

local _ = { neg_now, neg_inst_new, neg_ambig, neg_priv }
