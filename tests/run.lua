-- Test runner for spoke-lua. Usage: lua5.4 tests/run.lua [filter] (from the repo
-- root, normally via `lua tools/cli.lua tests` which locates a Lua 5.4 interpreter).
--
-- Optional filter argument:
--   (none)      run all tests under tests/
--   core        run only tests/{runtime,reactive,acceptance,tools,init_test,sanity_test}
--   examples    run only tests/examples/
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

-- Consume our own filter argument before luaunit sees it.
local filter = nil
if arg and #arg >= 1 and (arg[1] == "core" or arg[1] == "examples") then
  filter = table.remove(arg, 1)
end

-- Discover tests/**/*_test.lua (tests mirror the source tree, #2 decision),
-- sorted for deterministic order.
local files = {}
local pipe = io.popen("find tests -name '*_test.lua' 2>/dev/null")
for line in pipe:lines() do
  if filter == "core" then
    -- Only tests/{runtime,reactive,acceptance,tools} plus init_test and sanity_test.
    if line:match("^tests/reactive/") or line:match("^tests/runtime/")
       or line:match("^tests/acceptance/") or line:match("^tests/tools/")
       or line == "tests/init_test.lua" or line == "tests/sanity_test.lua" then
      files[#files + 1] = line
    end
  elseif filter == "examples" then
    -- Only tests/examples/.
    if line:match("^tests/examples/") then
      files[#files + 1] = line
    end
  else
    files[#files + 1] = line
  end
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
