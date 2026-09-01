-- Thin arch_view entrypoint. The library ships Lua modules only; the host owns
-- the exit code because cli.run returns a boolean and never exits itself.
-- Invoked by ./run-arch.sh, which puts the tool tree on the Lua path.
local ok = require("arch_view.cli").run(arg or {}, {
  command_name = "run-arch.sh",
  default_config_path = "tools/arch_view.config.json",
  default_project_root = ".",
})
os.exit(ok and 0 or 1)
