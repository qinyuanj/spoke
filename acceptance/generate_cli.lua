-- Command-line entry point for `acceptance-entrypoint-generator`.
--
-- Exit codes follow the APS generator spec: 0 generated, 1 input/output or
-- generation error, 2 command usage error.

local generator = require("acceptance.generator")

local M = {}

local USAGE = "usage: acceptance-entrypoint-generator <json-ir> <generated-test-output>\n"

-- Generates one entry point. `write` receives all output, defaulting to stdout.
function M.main(args, write)
  write = write or io.write

  if #args ~= 2 then
    write(USAGE)
    return 2
  end

  local metadata, err = generator.generate(args[1], args[2])
  if not metadata then
    write("error: " .. err .. "\n")
    return 1
  end

  for _, path in ipairs(metadata.generated_files) do
    write("generated " .. path .. "\n")
  end
  return 0
end

return M
