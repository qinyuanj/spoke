-- Dispatch for the acceptance command line: maps a subcommand to its entry
-- point and returns the process status, so every exit code is testable.
--
-- Exit codes follow the APS generator spec: 0 success, 1 input/output or
-- execution error, 2 command usage error.

local M = {}

local USAGE = "usage: acceptance/main.lua <generate|run> [args...]\n"

local COMMANDS = {
  generate = "acceptance.generate_cli",
  run = "acceptance.run_cli",
}

-- Runs `args[1]` with the remaining arguments. `write` receives all output,
-- defaulting to stdout.
function M.main(args, write)
  write = write or io.write

  local module = args[1] and COMMANDS[args[1]]
  if not module then
    write(USAGE)
    return 2
  end

  return require(module).main({ table.unpack(args, 2) }, write)
end

return M
