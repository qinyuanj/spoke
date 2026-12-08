local SpokeException = require("spoke.runtime.spoke_exception")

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

describe("SpokeException", function()

  it("captures_call_frames_when_the_host_has_debug", function()
    local exception = with_debug(true, function()
      return SpokeException.new("exc-b1")
    end)

    assert.is_truthy(exception.traceback, "the local lane must capture debug.traceback")
    assert.is_truthy(exception.traceback:find("stack traceback", 1, true))
  end)

  it("degrades_to_nil_when_debug_is_absent", function()
    local exception = with_debug(false, function()
      return SpokeException.new("exc-b3", "the-cause")
    end)

    assert.is_nil(exception.traceback)
    assert.is_true(SpokeException.is(exception))
    assert.are.same("exc-b3", exception.message)
    assert.are.same("the-cause", exception.cause)
  end)

end)
