local Computation = require("src.spoke.reactive.computation")
local EffectBuilder = require("src.spoke.reactive.effect_builder")
local LambdaEpoch = require("src.spoke.runtime.lambda_epoch")
local State = require("src.spoke.reactive.state")

local function is_signal(value)
  return type(value) == "table"
    and type(value.now) == "function"
    and type(value.subscribe) == "function"
    and type(value.unsubscribe) == "function"
end

-- An Effect runs an EffectBlock and re-runs whenever any of its triggers fire.
-- It also covers the upstream Effect<T> form: when the block returns a signal,
-- the Effect mirrors that signal's current value through now/subscribe/unsubscribe.
local Effect = Computation.extend("Effect", {
  constructor = function(self, block, triggers)
    if type(block) ~= "function" then
      error("Effect.new expects a block function", 2)
    end
    Computation.constructor(self, triggers)
    self._block = block
    -- Output state for the signal-producing form. Side-effect effects simply
    -- leave this at nil; the same state is reused across reruns.
    self._output_state = State.new()
  end,

  on_run = function(self, s)
    local builder = EffectBuilder.new(function(signal)
      self:_add_dynamic_trigger(signal)
    end, s)

    local result = self._block(builder)

    local result_is_signal = is_signal(result)
    if result_is_signal then
      builder:subscribe(result, function(value)
        self._output_state:set(value)
      end)
    end

    -- Mirror the signal's current value through the output state. This is done
    -- in a child epoch so that downstream observers see a stable update order
    -- matching upstream's deferred initializer.
    builder:call(LambdaEpoch.new("Deferred Initializer", function()
      return function()
        if result_is_signal then
          self._output_state:set(result:now())
        else
          self._output_state:set(nil)
        end
      end
    end))
  end,
})

-- Effect:now() mirrors the output state of the signal-producing form.

function Effect:now()
  return self._output_state:now()
end

function Effect:subscribe(fn)
  return self._output_state:subscribe(fn)
end

function Effect:unsubscribe(fn)
  return self._output_state:unsubscribe(fn)
end

return Effect
