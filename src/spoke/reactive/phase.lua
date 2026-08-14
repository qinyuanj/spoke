local Computation = require("src.spoke.reactive.computation")
local EffectBuilder = require("src.spoke.reactive.effect_builder")

-- Collects trailing trigger arguments: varargs of triggers, a single trigger,
-- or a single array of triggers. Returns an empty table when absent.
local function collect_triggers(...)
  local count = select("#", ...)
  if count == 0 then
    return {}
  end
  if count == 1 then
    local only = ...
    if type(only) == "table" and type(only.subscribe) ~= "function" then
      -- an array of triggers
      local triggers = {}
      for _, t in ipairs(only) do
        triggers[#triggers + 1] = t
      end
      return triggers
    end
    -- a single trigger
    return { only }
  end
  -- multiple trailing triggers
  local triggers = {}
  for i = 1, count do
    triggers[#triggers + 1] = select(i, ...)
  end
  return triggers
end

-- A Phase is a Computation that mounts its block only while `mount_when` is
-- true. The boolean signal is always a static dependency; when it becomes false
-- the previous block is cleaned up and nothing is remounted. Additional
-- triggers may still schedule the Phase while false, but the block remains
-- unmounted. Dynamic dependencies read by the block are dropped while false.
local Phase = Computation.extend("Phase", {
  constructor = function(self, mount_when, block, ...)
    local triggers = collect_triggers(...)
    -- mount_when is an additional static dependency beyond explicit triggers.
    triggers[#triggers + 1] = mount_when
    Computation.constructor(self, triggers)
    self._mount_when = mount_when
    self._block = block
  end,

  on_run = function(self, s)
    if self._mount_when:now() then
      local builder = EffectBuilder.new(function(signal)
        self:_add_dynamic_trigger(signal)
      end, s)
      if self._block ~= nil then
        self._block(builder)
      end
    end
  end,
})

return Phase
