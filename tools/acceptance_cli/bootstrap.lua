-- Puts the repository tool tree on package.path so the acceptance4lua CLI
-- modules load from the installed rock. Returns true, or nil plus an error
-- when the tree is missing.
package.path = table.concat({ "./tools/?.lua", "./tools/?/init.lua", package.path }, ";")
local tool_path = require("foundation.tool_path")

local function load_tool_tree()
  local assigns, err = tool_path.env_assigns()
  if not assigns then
    return nil, err
  end
  package.path = assigns.LUA_PATH .. ";" .. package.path
  return true
end

return load_tool_tree
