local Computation = require("common.packages.spoke.reactive.computation")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")

---@class Spoke.Reaction: Spoke.Computation
---@field _block (fun(s: Spoke.EffectBuilder))?
---@field new fun(name_or_block: string | fun(s: Spoke.EffectBuilder)?, block_or_triggers?: fun(s: Spoke.EffectBuilder) | Spoke.TriggerList, triggers?: Spoke.TriggerList): Spoke.Reaction
local Reaction = Computation.extend("Reaction", {
  auto_arm_tick_after_init = false,

  ---@param self Spoke.Reaction
  ---@param block? fun(s: Spoke.EffectBuilder)
  ---@param triggers? Spoke.TriggerList
  constructor = function(self, block, triggers)
    Computation.constructor(self, triggers)
    self._block = block
  end,

  ---@param self Spoke.Reaction
  ---@param s Spoke.EpochBuilder
  on_run = function(self, s)
    if self._block ~= nil then
      self._block(EffectBuilder.new(function(signal)
        self:_add_dynamic_trigger(signal)
      end, s))
    end
  end,
})

return Reaction
