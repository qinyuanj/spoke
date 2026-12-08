-- Positive consumer type probe: must pass emmylua_check with 0 warnings/errors.
local spoke = require("common.packages.spoke.api")
local spoke_eggy = require("common.packages.spoke_eggy.api")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")

local count = spoke.State.new(10)
---@type integer
local ok_now = count:now()
count:set(20)
count:update(function(cur)
  ---@type integer
  local ok_cur = cur
  return ok_cur + 1
end)
count:subscribe(function(val)
  ---@type integer
  local ok_val = val
  local _ = ok_val
end)

local named_num = spoke.State.new("hp", 100)
---@type integer
local ok_named_num = named_num:now()

local label = spoke.State.named("label", "hello", function(a, b)
  return a:lower() == b:lower()
end)
---@type string
local ok_label = label:now()
label:set("world")

---@type Spoke.Trigger<integer>
local damage = spoke.Trigger.new("damage")
damage:invoke(42)
damage:subscribe(function(amount)
  ---@type integer
  local ok_amount = amount
  local _ = ok_amount
end)

local tree = spoke.SpokeTree.spawn("Root", spoke.Effect.new("Init", function(s)
  ---@type integer
  local v = s:d(count)

  local doubled = s:memo(function(m)
    return m:d(count) * 2
  end)
  ---@type integer
  local ok_memo = doubled:now()
  ---@type integer
  local ok_memo_d = s:d(doubled)

  local formatted = s:memo("fmt", function(m)
    return tostring(m:d(count))
  end)
  ---@type string
  local ok_fmt = formatted:now()

  local mirrored = s:effect(function(e)
    local _ = e:d(count)
    return formatted
  end)
  ---@type string
  local ok_mirrored = mirrored:now()

  s:effect("side-effect", function(e)
    e:log(e:d(count))
  end)

  local dock = s:dock("items")
  local docked_eff = dock:effect("item-1", function(e)
    local _ = e:d(count)
    return label
  end)
  ---@type string
  local ok_docked = docked_eff:now()

  local _ = { v, ok_memo, ok_memo_d, ok_fmt, ok_mirrored, ok_docked }
end))
tree:dispose()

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
  spoke_eggy.connect(s, fake_unit.Destroying, function() end)
  ---@type boolean
  local alive = s:d(self.is_alive)
  local _ = alive
end, {
  logger = {
    error = function(_, msg)
      local _ = msg
    end,
  },
})
---@type Spoke.SpokeException?
local fault = beh.root.fault
SpokeRuntime.batch(function(delta)
  count:set(count:now() + delta)
end, 1)
spoke.batch(function(delta)
  count:set(count:now() + delta)
end, 1)
beh:dispose()

local _ = { ok_now, ok_named_num, ok_label, fault }
