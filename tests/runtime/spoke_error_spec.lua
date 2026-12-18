local SpokeError = require("common.packages.spoke.runtime.spoke_error")

-- A host decides whether a stack is capturable at all. SE removes the debug
-- library but keeps a global `traceback` that stands in for debug.traceback
-- (docs/research/eggy-u5-lua-runtime.md), so each case installs one of the three
-- host shapes for the duration of the call. A table of overrides cannot express
-- "remove this global" (a nil value leaves no key), hence the explicit fields.
-- Only the code under test runs inside the window: luassert itself needs `debug`,
-- so every assertion stays outside (same rule as tests/sandbox/restricted_globals.lua).
local function with_host(host, fn)
  local saved_debug = rawget(_G, "debug")
  local saved_traceback = rawget(_G, "traceback")
  local saved_mt = getmetatable(_G)
  rawset(_G, "debug", host.debug and saved_debug or nil)
  rawset(_G, "traceback", host.traceback or nil)
  if host.metatable ~= nil then
    setmetatable(_G, host.metatable)
  end

  local ok, result = pcall(fn)

  if host.metatable ~= nil then
    setmetatable(_G, saved_mt)
  end
  rawset(_G, "debug", saved_debug)
  rawset(_G, "traceback", saved_traceback)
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
    local result = with_host({ debug = false, traceback = false }, function()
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
    local result = with_host({ debug = true, traceback = false }, function()
      return capture(function()
        SpokeError.log("log-a2")
      end)
    end)

    assert.is_true(result.ok, tostring(result.err))
    assert.are.same(1, #result.lines)
    assert.is_truthy(result.lines[1]:find("stack traceback", 1, true),
      "the local lane must still append debug.traceback frames")
  end)

  it("falls_back_to_the_SE_global_traceback_without_debug", function()
    local result = with_host({ debug = false, traceback = function(message, level)
      return "SE-STACK@" .. tostring(level) .. tostring(message)
    end }, function()
      return capture(function()
        SpokeError.log("log-a3")
      end)
    end)

    assert.is_true(result.ok, tostring(result.err))
    assert.are.same(1, #result.lines)
    assert.is_truthy(result.lines[1]:find("SE-STACK@2", 1, true),
      "a host with only the global traceback must still yield a stack")
  end)

  it("prefers_debug_provided_through_global_metatable_over_traceback", function()
    local result = with_host({
      debug = false,
      traceback = function()
        return "FALLBACK-TRACEBACK"
      end,
      metatable = {
        __index = {
          debug = {
            traceback = function(message, level)
              return "MT-DEBUG@" .. tostring(level) .. tostring(message)
            end,
          },
        },
      },
    }, function()
      return capture(function()
        SpokeError.log("log-mt")
      end)
    end)

    assert.is_true(result.ok, tostring(result.err))
    assert.are.same(1, #result.lines)
    assert.is_truthy(result.lines[1]:find("MT-DEBUG@2", 1, true))
  end)

  it("degrades_to_the_bare_message_when_neither_exists", function()
    local result = with_host({ debug = false, traceback = false }, function()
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
