-- Public acceptance step registry for spoke-lua.
--
-- Keep the external seam stable while separating runtime behavior from
-- repository-distribution behavior. The generated acceptance entrypoints and
-- step-handler tests only know this module.

local reactive = require("acceptance.steps.reactive")
local repository = require("acceptance.steps.repository")

local M = {}

function M.handlers()
  local handlers = {}
  for _, provider in ipairs({ reactive.handlers, repository.handlers }) do
    for text, handler in pairs(provider()) do
      handlers[text] = handler
    end
  end
  return handlers
end

return M
