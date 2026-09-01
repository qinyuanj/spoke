-- JSON document decoding for the acceptance pipeline: assembles objects,
-- arrays and literal tokens from the scanner in acceptance.json_scan.
--
-- The JSON null sentinel lives here so a decode/encode round trip preserves
-- null identity through acceptance/json.lua.

local scan = require("acceptance.json_scan")

local M = {}

-- Distinct value for JSON null, so a null inside an array does not truncate it.
M.null = setmetatable({}, { __tostring = function() return "null" end })

local literals = {
  ["true"] = { true, 4 },
  ["false"] = { false, 5 },
  ["null"] = { M.null, 4 },
}

-- Returns the literal value at `pos` and its width, or nothing when the text
-- does not start with a literal keyword.
local function literal_at(text, pos)
  for literal, entry in pairs(literals) do
    if text:sub(pos, pos + entry[2] - 1) == literal then
      return entry[1], entry[2]
    end
  end
end

-- Expects a container terminator after an item: returns the index after the
-- closing bracket (with `true`) or after the comma and trailing whitespace
-- (with `false`).
local function container_delimiter(text, i, close, message)
  local char = text:sub(i, i)
  if char == close then
    return i + 1, true
  end
  if char ~= "," then
    scan.fail(text, i, message)
  end
  return scan.skip_space(text, i + 1), false
end

local decode_value

local function decode_array(text, pos)
  local out = {}
  local i = scan.skip_space(text, pos + 1)
  if text:sub(i, i) == "]" then
    return out, i + 1
  end
  while true do
    local value
    value, i = decode_value(text, i)
    out[#out + 1] = value
    local stop, at_end = container_delimiter(
      text, scan.skip_space(text, i), "]", "expected ',' or ']'")
    if at_end then
      return out, stop
    end
    i = stop
  end
end

-- Parses one `"key":` prefix; returns the key and the index of its value.
local function object_entry(text, i)
  if text:sub(i, i) ~= '"' then
    scan.fail(text, i, "expected object key")
  end
  local key
  key, i = scan.decode_string(text, i)
  i = scan.skip_space(text, i)
  if text:sub(i, i) ~= ":" then
    scan.fail(text, i, "expected ':'")
  end
  return key, scan.skip_space(text, i + 1)
end

local function decode_object(text, pos)
  local out = {}
  local i = scan.skip_space(text, pos + 1)
  if text:sub(i, i) == "}" then
    return out, i + 1
  end
  while true do
    local key
    key, i = object_entry(text, i)
    local value
    value, i = decode_value(text, i)
    out[key] = value
    local stop, at_end = container_delimiter(
      text, scan.skip_space(text, i), "}", "expected ',' or '}'")
    if at_end then
      return out, stop
    end
    i = stop
  end
end

local container_decoders = {
  ["{"] = decode_object,
  ["["] = decode_array,
  ['"'] = scan.decode_string,
}

decode_value = function(text, pos)
  local char = text:sub(pos, pos)
  local decoder = container_decoders[char]
  if decoder then
    return decoder(text, pos)
  end
  local literal, width = literal_at(text, pos)
  if literal ~= nil then
    return literal, pos + width
  end
  if char:match("^[-0-9]$") then
    return scan.decode_number(text, pos)
  end
  scan.fail(text, pos, "unexpected character '" .. char .. "'")
end

-- Decodes a JSON document into Lua values. Objects become tables keyed by
-- string, arrays become sequences, and null becomes `M.null`.
function M.decode(text)
  if type(text) ~= "string" then
    error("json: decode expects a string", 0)
  end
  local pos = scan.skip_space(text, 1)
  local value, stop = decode_value(text, pos)
  stop = scan.skip_space(text, stop)
  if stop <= #text then
    scan.fail(text, stop, "trailing content")
  end
  return value
end

return M
