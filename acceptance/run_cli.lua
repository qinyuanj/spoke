-- Command-line entry point for the normal acceptance run: loads the generated
-- entry points in a directory, runs them, and reports.
--
-- Exit codes: 0 all executions passed, 1 failures or infrastructure error,
-- 2 command usage error.

local M = {}

local USAGE = "usage: run-acceptance <generated-test-dir>\n"

local function generated_files(dir)
  local pipe = io.popen(string.format("ls -1 '%s'/*_acceptance_test.lua 2>/dev/null", dir))
  if not pipe then
    return {}
  end

  local files = {}
  for line in pipe:lines() do
    files[#files + 1] = line
  end
  pipe:close()
  table.sort(files)
  return files
end

local function report_execution(write, execution)
  if execution.ok then
    write(string.format("  ok   %s\n", execution.name))
  else
    write(string.format("  FAIL %s\n    %s\n", execution.name, execution.message))
  end
end

-- Runs every generated entry point under `args[1]`. `write` receives all
-- output, defaulting to stdout.
function M.main(args, write)
  write = write or io.write

  if #args ~= 1 then
    write(USAGE)
    return 2
  end

  local files = generated_files(args[1])
  if #files == 0 then
    write(string.format("error: no generated acceptance tests in %s\n", args[1]))
    return 1
  end

  local passed, failed = 0, 0
  for _, file in ipairs(files) do
    local chunk, load_err = loadfile(file)
    if not chunk then
      write(string.format("error: cannot load %s: %s\n", file, load_err))
      return 1
    end

    local entrypoint = chunk()
    local report = entrypoint.run()
    write(string.format("Feature: %s\n", report.feature))
    for _, execution in ipairs(report.executions) do
      report_execution(write, execution)
    end
    passed = passed + report.passed
    failed = failed + report.failed
  end

  write(string.format("%d passed, %d failed\n", passed, failed))
  return failed == 0 and 0 or 1
end

return M
