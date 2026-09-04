-- Launcher for the acceptance command line, run from the repo root:
--   lua5.4 acceptance/main.lua generate <json-ir> <generated-test-output>
--   lua5.4 acceptance/main.lua run <generated-test-dir>
--
-- Normally invoked through ./acceptance-entrypoint-generator and
-- `lua tools/cli.lua acceptance`, which locate the Lua 5.4 interpreter first.
-- Everything except interpreter setup and the process exit lives in
-- acceptance/cli.lua.

package.path = table.concat({ "./?.lua", "./?/init.lua", package.path }, ";")

os.exit(require("acceptance.cli").main(arg))
