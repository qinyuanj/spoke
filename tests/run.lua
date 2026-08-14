-- Test runner for spoke-lua. Usage: lua5.4 tests/run.lua (from the repo root,
-- normally via ./run-tests.sh which locates a Lua 5.4 interpreter).
--
-- package.path strategy (same scheme in tests and in the 蛋仔 host):
--   library modules resolve repo-root-relative, e.g.
--     require("spoke.runtime.epoch") -> ./spoke/runtime/epoch.lua
--   In the host, the directory holding these files must be on package.path
--   (or the files loaded by the host's equivalent mechanism). LuaUnit itself
--   is vendored under tests/vendor so the toolchain has zero env dependencies.

package.path = table.concat({
  "./?.lua",
  "./?/init.lua",
  "./tests/vendor/?.lua",
  package.path,
}, ";")

-- Discover tests/test_*.lua, sorted for deterministic order.
local files = {}
local pipe = io.popen("ls tests/test_*.lua 2>/dev/null")
for line in pipe:lines() do
  files[#files + 1] = line
end
pipe:close()
table.sort(files)

if #files == 0 then
  io.stderr:write("no test files found (tests/test_*.lua)\n")
  os.exit(1)
end

-- Each test file defines global Test* tables and returns nothing; the suite
-- runs once here.
for _, file in ipairs(files) do
  local mod = file:gsub("%.lua$", ""):gsub("/", ".")
  require(mod)
end

local lu = require("luaunit")
os.exit(lu.LuaUnit.run())
