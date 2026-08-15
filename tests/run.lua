-- Test runner for spoke-lua. Usage: lua5.4 tests/run.lua (from the repo root,
-- normally via ./run-tests.sh which locates a Lua 5.4 interpreter).
--
-- package.path strategy (local toolchain only — the 蛋仔 host sandbox removes
-- the package library; there the library is physically placed at src/spoke/
-- under the script root, see docs/eggy-host-integration-guide.md):
--   library modules resolve repo-root-relative, e.g.
--     require("src.spoke.runtime.epoch") -> ./src/spoke/runtime/epoch.lua
--   LuaUnit itself is vendored under tests/vendor so the toolchain has zero
--   env dependencies.

package.path = table.concat({
  "./?.lua",
  "./?/init.lua",
  "./tests/vendor/?.lua",
  package.path,
}, ";")

-- Discover tests/**/*_test.lua (tests mirror the source tree, #2 decision),
-- sorted for deterministic order.
local files = {}
local pipe = io.popen("find tests -name '*_test.lua' 2>/dev/null")
for line in pipe:lines() do
  files[#files + 1] = line
end
pipe:close()
table.sort(files)

if #files == 0 then
  io.stderr:write("no test files found (tests/**/*_test.lua)\n")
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
