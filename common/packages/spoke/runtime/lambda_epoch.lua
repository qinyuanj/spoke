local Epoch = require("common.packages.spoke.runtime.epoch")

---@alias Spoke.LambdaInitFn fun(s: Spoke.EpochBuilder): Spoke.EpochTickFn?

---@class Spoke.LambdaEpoch: Spoke.Epoch
---@field _init_fn Spoke.LambdaInitFn
---@field new fun(name_or_init: string | Spoke.LambdaInitFn, init_fn?: Spoke.LambdaInitFn): Spoke.LambdaEpoch
local LambdaEpoch = Epoch.extend("LambdaEpoch", {
  ---@param self Spoke.LambdaEpoch
  ---@param init_fn Spoke.LambdaInitFn
  constructor = function(self, init_fn)
    self._init_fn = init_fn
  end,

  ---@param self Spoke.LambdaEpoch
  ---@param s Spoke.EpochBuilder
  ---@return Spoke.EpochTickFn?
  init = function(self, s)
    return self._init_fn(s)
  end,
})

return LambdaEpoch
