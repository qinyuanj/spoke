-- crap4lua adapter: bridges the analyzer to this project's test runner.
--
-- The adapter's only coverage obligation is to run the suite under LuaCov and
-- leave a standard luacov report at opts.report_path. ./run-coverage.sh owns
-- that wiring, so the adapter shells out to it rather than duplicating the
-- LuaCov setup.
local COVERAGE_REPORT = "tmp/coverage/luacov.report.out"

local function read_all(path)
  local handle = io.open(path, "rb")
  if not handle then
    return nil
  end
  local contents = handle:read("a")
  handle:close()
  return contents
end

local function write_all(path, contents)
  local handle = assert(io.open(path, "wb"))
  handle:write(contents)
  handle:close()
end

local function lane_suite(lane)
  return { name = lane, tests = { { name = lane, run = function() end } } }
end

return {
  resolve_suites = function(lane, mode)
    return { lane_suite(lane) }, mode
  end,

  run = function(suites, opts)
    local lane = suites[1] and suites[1].name or "core"
    local ok = os.execute("./run-coverage.sh " .. lane .. " >/dev/null 2>&1")
    local report = read_all(COVERAGE_REPORT)
    if report and opts and opts.report_path and opts.report_path ~= COVERAGE_REPORT then
      write_all(opts.report_path, report)
    end
    return {
      total = 1,
      failed = not ok,
      failures = ok and {} or { "run-coverage.sh failed for lane " .. lane },
    }
  end,

  discover_specs = function()
    local specs = {}
    local pipe = io.popen("find tests -name '*_test.lua' 2>/dev/null")
    for line in pipe:lines() do
      specs[#specs + 1] = line
    end
    pipe:close()
    table.sort(specs)
    return specs
  end,
}
