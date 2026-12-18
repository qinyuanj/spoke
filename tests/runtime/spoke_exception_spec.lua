local SpokeException = require("common.packages.spoke.runtime.spoke_exception")

-- A host decides whether a stack is capturable at all. SE removes the debug
-- library but keeps a global `traceback` that stands in for debug.traceback
-- (docs/research/eggy-u5-lua-runtime.md), so each case installs one of the three
-- host shapes for the duration of the call. A table of overrides cannot express
-- "remove this global" (a nil value leaves no key), hence the explicit fields.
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

describe("SpokeException", function()

  it("captures_call_frames_when_the_host_has_debug", function()
    local exception = with_host({ debug = true, traceback = false }, function()
      return SpokeException.new("exc-b1")
    end)

    assert.is_truthy(exception.traceback, "the local lane must capture debug.traceback")
    assert.is_truthy(exception.traceback:find("stack traceback", 1, true))
  end)

  it("falls_back_to_the_SE_global_traceback_without_debug", function()
    local exception = with_host({ debug = false, traceback = function(message, level)
      return "SE-EXC@" .. tostring(level) .. tostring(message)
    end }, function()
      return SpokeException.new("exc-b2")
    end)

    assert.are.same("SE-EXC@3", exception.traceback)
  end)

  it("prefers_debug_provided_through_global_metatable_over_traceback", function()
    local exception = with_host({
      debug = false,
      traceback = function()
        return "FALLBACK-TRACEBACK"
      end,
      metatable = {
        __index = {
          debug = {
            traceback = function(message, level)
              return "MT-EXC@" .. tostring(level) .. tostring(message)
            end,
          },
        },
      },
    }, function()
      return SpokeException.new("exc-mt")
    end)

    assert.are.same("MT-EXC@3", exception.traceback)
  end)

  it("degrades_to_nil_when_neither_exists", function()
    local exception = with_host({ debug = false, traceback = false }, function()
      return SpokeException.new("exc-b3", "the-cause")
    end)

    assert.is_nil(exception.traceback)
    assert.is_true(SpokeException.is(exception))
    assert.are.same("exc-b3", exception.message)
    assert.are.same("the-cause", exception.cause)
  end)

end)
