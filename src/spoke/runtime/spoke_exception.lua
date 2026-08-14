local SpokeException = {}
SpokeException.__index = SpokeException

function SpokeException.new(message, cause, epoch, phase, stack_snapshot)
  stack_snapshot = stack_snapshot or {
    {
      epoch = epoch,
      type = phase,
      phase = phase,
    },
  }
  return setmetatable({
    message = message,
    cause = cause,
    inner = cause,
    epoch = epoch,
    phase = phase,
    stack_snapshot = stack_snapshot,
    stack = stack_snapshot,
    traceback = debug.traceback("", 3),
  }, SpokeException)
end

function SpokeException.is(value)
  return type(value) == "table" and getmetatable(value) == SpokeException
end

function SpokeException:__tostring()
  local cause = tostring(self.cause)
  local frames = {}
  for index, frame in ipairs(self.stack_snapshot or {}) do
    frames[index] = tostring(frame.type or frame.phase or "Frame")
      .. " " .. tostring(frame.epoch or "<unknown>")
  end
  local trace = #frames > 0 and ("\n" .. table.concat(frames, "\n")) or ""
  return self.message .. trace .. "\n" .. cause
end

return SpokeException
