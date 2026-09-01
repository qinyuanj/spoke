-- Entry point support for generated acceptance tests.
--
-- A generated test embeds its JSON IR and calls `new`; everything else — step
-- lookup, scenario expansion, assertions — belongs to the acceptance runtime
-- and the project step handlers.

local json = require("acceptance.json")
local runtime = require("acceptance.runtime")
local steps = require("acceptance.steps")

local M = {}

-- Builds the runnable entry point for one embedded IR document.
function M.new(ir_text)
  local ir = json.decode(ir_text)
  return {
    feature = ir.name,
    run = function()
      return runtime.run(ir, steps.registry())
    end,
  }
end

return M
