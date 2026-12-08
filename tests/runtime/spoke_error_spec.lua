local SpokeError = require("spoke.runtime.spoke_error")

-- Only the code under test runs inside the window: luassert itself needs `debug`,
-- so every assertion stays outside (same rule as tests/sandbox/restricted_globals.lua).
local function with_debug(enabled, fn)
  local saved_debug = rawget(_G, "debug")
  rawset(_G, "debug", enabled and saved_debug or nil)

  local ok, result = pcall(fn)

  rawset(_G, "debug", saved_debug)
  if not ok then
    error(result, 0)
  end
  return result
end

-- SpokeError.log writes through `print`; collect the lines instead of letting them
-- land in the middle of the busted report.
local function capture(fn)
  local lines = {}
  local real_print = rawget(_G, "print")
  rawset(_G, "print", function(...)
    local parts = {}
    for i = 1, select("#", ...) do
      parts[i] = tostring((select(i, ...)))
    end
    lines[#lines + 1] = table.concat(parts, "\t")
  end)

  local ok, err = pcall(fn)

  rawset(_G, "print", real_print)
  return { ok = ok, err = err, lines = lines }
end

describe("SpokeError.log", function()

  it("writes_the_message_and_the_cause", function()
    local result = with_debug(false, function()
      return capture(function()
        SpokeError.log("log-a1", "the-cause")
      end)
    end)

    assert.is_true(result.ok, tostring(result.err))
    assert.are.same(1, #result.lines)
    assert.is_truthy(result.lines[1]:find("log-a1", 1, true))
    assert.is_truthy(result.lines[1]:find("the-cause", 1, true))
  end)

  it("carries_call_frames_when_the_host_has_debug", function()
    local result = with_debug(true, function()
      return capture(function()
        SpokeError.log("log-a2")
      end)
    end)

    assert.is_true(result.ok, tostring(result.err))
    assert.are.same(1, #result.lines)
    assert.is_truthy(result.lines[1]:find("stack traceback", 1, true),
      "the local lane must still append debug.traceback frames")
  end)

  it("degrades_to_the_bare_message_when_debug_is_absent", function()
    local result = with_debug(false, function()
      return capture(function()
        SpokeError.log("log-a4")
      end)
    end)

    assert.is_true(result.ok, tostring(result.err))
    assert.are.same(1, #result.lines)
    assert.is_truthy(result.lines[1]:find("log-a4", 1, true))
    assert.is_nil(result.lines[1]:find("stack traceback", 1, true))
  end)

  it("leaves_the_log_hook_replaceable_and_default_logger_routed_through_it", function()
    local previous = SpokeError.log
    local seen = {}
    SpokeError.log = function(message)
      seen[#seen + 1] = tostring(message)
    end

    local ok, err = pcall(function()
      SpokeError.default_logger:log("log-a5")
      SpokeError.default_logger:error("log-a6")
    end)

    SpokeError.log = previous
    assert.is_true(ok, tostring(err))
    assert.are.same({ "log-a5", "log-a6" }, seen)
  end)

end)
