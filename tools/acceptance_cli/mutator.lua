-- tools/acceptance_cli/mutator.lua — host wrapper for the acceptance4lua
-- gherkin-mutator command. Run from the repo root.
local bootstrap = require("tools.acceptance_cli.bootstrap")
local ok, err = bootstrap()
if not ok then
  io.stderr:write(tostring(err) .. "\n")
  os.exit(1)
end
os.exit(require("acceptance4lua.cli.mutator").main(arg))
