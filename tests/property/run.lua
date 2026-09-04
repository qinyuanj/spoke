-- Property-test runner for spoke-lua. Usage: lua5.4 tests/property/run.lua
-- (from the repo root, normally via `lua tools/cli.lua property` which locates a Lua 5.4
-- interpreter).
--
-- Deliberately separate from tests/run.lua: properties are excluded from the
-- normal suite by name, so this runner discovers tests/property/**/*_property.lua
-- instead of tests/**/*_test.lua. The seed is printed by the harness before
-- any case runs; SPOKE_PROPERTY_SEED / SPOKE_PROPERTY_CASES tune it.

package.path = table.concat({
  "./?.lua",
  "./?/init.lua",
  "./tools/?.lua",
  "./tests/vendor/?.lua",
  package.path,
}, ";")

-- The acceptance pipeline (pinned by the json/sha256 properties) ships as a
-- rock in the tool tree; put that tree on package.path when it exists so the
-- whole property lane still starts without the analysis tools installed.
local ok_tree, assigns = pcall(function()
  return require("foundation.tool_path").env_assigns()
end)
if ok_tree and type(assigns) == "table" then
  package.path = table.concat({ assigns.LUA_PATH, package.path }, ";")
end

local files = {}
local pipe = io.popen("find tests/property -name '*_property.lua' 2>/dev/null")
for line in pipe:lines() do
  files[#files + 1] = line
end
pipe:close()
table.sort(files)

if #files == 0 then
  io.stderr:write("no property files found (tests/property/**/*_property.lua)\n")
  os.exit(1)
end

-- Property files register their properties by calling property.forall at
-- load time; the harness runs them once here.
local property = require("tests.property.support.property")
for _, file in ipairs(files) do
  local mod = file:gsub("%.lua$", ""):gsub("/", ".")
  require(mod)
end

os.exit(property.run_all() and 0 or 1)
