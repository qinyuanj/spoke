-- Thin crap4lua entrypoint. crap4lua ships no executable of its own: the host
-- supplies this script and the analyzer runs from the installed rock.
-- Invoked by `lua tools/cli.lua crap`, which puts the tool tree on the Lua path.
os.exit(require("crap4lua.cli").run(arg, {
  command_name = "lua tools/cli.lua crap",
  default_config = "tools/crap4lua.config.lua",
  default_report_out = "tmp/crap_report.json",
  default_gate_threshold = 10,
  tmp_root = "tmp",
}))
