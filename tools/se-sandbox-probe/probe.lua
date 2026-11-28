-- [WF-PROBE] SE sandbox probe: _VERSION, __mode, table keys.
-- Run from the runtime, not the editor:
--   editor-cli exec --platform server --file tools/se-sandbox-probe/probe.lua --json
-- Every line carries the [WF-PROBE] marker so one log grep collects the whole run.

local M = "[WF-PROBE]"

local function say(fact, text)
  print(M .. " " .. fact .. " " .. tostring(text))
end

say("BEGIN", "se-sandbox-probe")

-- F0: what the VM says about itself. These bound how F1 and F2 can be read.
say("F0", "_VERSION=" .. tostring(_VERSION))
say("F0", "collectgarbage=" .. type(collectgarbage))
say("F0", "math.maxinteger=" .. tostring(math.maxinteger))
say("F0", "math.type(1)=" .. tostring(math.type and math.type(1) or "no-math.type"))
do
  local ok, value = pcall(function() return 1 << 3 end)
  say("F0", "shift_1<<3=" .. tostring(ok) .. ":" .. tostring(value))
end

-- F1: are table keys restricted to numbers and strings?
do
  local t = {}
  local obj = {}
  local ok_write, err_write = pcall(function() t[obj] = "obj" end)
  say("F1", "table_key_write=" .. tostring(ok_write) .. " err=" .. tostring(err_write))
  local ok_read, value = pcall(function() return t[obj] end)
  say("F1", "table_key_read=" .. tostring(ok_read) .. " value=" .. tostring(value))
  local ok_bool, bool_value = pcall(function() t[true] = "bool"; return t[true] end)
  say("F1", "boolean_key=" .. tostring(ok_bool) .. ":" .. tostring(bool_value))
  local ok_float, float_value = pcall(function() t[2.5] = "float"; return t[2.5] end)
  say("F1", "float_key=" .. tostring(ok_float) .. ":" .. tostring(float_value))
end

-- F2: is __mode accepted, stripped at set time, or ignored at collection time?
do
  local ok_set, weak_or_err = pcall(function()
    return setmetatable({}, { __mode = "k" })
  end)
  say("F2", "setmetatable_mode=" .. tostring(ok_set) .. " err=" .. tostring(ok_set and "none" or weak_or_err))
  if ok_set then
    local weak = weak_or_err
    local mt = getmetatable(weak)
    say("F2", "metatable_seen=" .. type(mt) .. " mode=" .. tostring(type(mt) == "table" and mt.__mode or "n/a"))
    local key = {}
    weak[key] = "payload"
    say("F2", "hold_before_gc=" .. tostring(next(weak) ~= nil))
    key = nil
    if type(collectgarbage) == "function" then
      local ok_gc = pcall(collectgarbage, "collect")
      say("F2", "forced_collect=" .. tostring(ok_gc))
    else
      say("F2", "forced_collect=unavailable")
    end
    say("F2", "hold_after_gc=" .. tostring(next(weak) ~= nil))
    if next(weak) ~= nil and type(collectgarbage) ~= "function" then
      -- Without a forced collection, only allocation pressure can reveal a weak table.
      local litter = {}
      for i = 1, 20000 do litter[i] = { i } end
      litter = nil
      say("F2", "held_after_pressure=" .. tostring(next(weak) ~= nil))
    end
  end
end

-- F2b: __gc is the sibling restriction in the same whitelist row.
do
  local ok_gc, err = pcall(function()
    return setmetatable({}, { __gc = function() end })
  end)
  say("F2b", "setmetatable_gc=" .. tostring(ok_gc) .. " err=" .. tostring(ok_gc and "none" or err))
end

-- F3: unprobed standard globals and helpers outside the minimal whitelist table.
do
  say("F3", "rawget=" .. type(rawget) .. " rawset=" .. type(rawset) .. " rawequal=" .. type(rawequal))
  say("F3", "math.ult=" .. type(math and math.ult))
  if type(math) == "table" and type(math.ult) == "function" then
    say("F3", "ult_check=" .. tostring(math.ult(1, -1)) .. ":" .. tostring(math.ult(-1, 1)))
  end
  say("F3", "table.pack=" .. type(table and table.pack) .. " table.unpack=" .. type(table and table.unpack))
end

say("END", "se-sandbox-probe")
