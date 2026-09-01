-- Launcher for the acceptance command line, run from the repo root:
--   lua5.4 acceptance/main.lua generate <json-ir> <generated-test-output>
--   lua5.4 acceptance/main.lua run <generated-test-dir>
--
-- Normally invoked through ./acceptance-entrypoint-generator and
-- ./run-acceptance.sh, which locate the Lua 5.4 interpreter first.

package.path = table.concat({ "./?.lua", "./?/init.lua", package.path }, ";")

local MODULES = {
  generate = "acceptance.generate_cli",
  run = "acceptance.run_cli",
}

local command = table.remove(arg, 1)
local module = command and MODULES[command]
if not module then
  io.write("usage: acceptance/main.lua <generate|run> [args...]\n")
  os.exit(2)
end

os.exit(require(module).main(arg))
