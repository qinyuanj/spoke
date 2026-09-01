-- JSON encoding for the acceptance pipeline: encodes each Lua value through a
-- per-kind dispatch, sorting object keys so generated output is deterministic.
--
-- Scope: the APS JSON IR transport (see .swarmforge/tools/
-- Acceptance-Pipeline-Specification/parser-spec.md) and generator metadata.

local decode = require("acceptance.json_decode")

local M = {}

local NULL = decode.null

local escape_of = {
  ['"'] = '\\"',
  ["\\"] = "\\\\",
  ["\b"] = "\\b",
  ["\f"] = "\\f",
  ["\n"] = "\\n",
  ["\r"] = "\\r",
  ["\t"] = "\\t",
}

local function encode_string(value)
  local escaped = value:gsub('[%c"\\]', function(char)
    return escape_of[char] or string.format("\\u%04x", char:byte())
  end)
  return '"' .. escaped .. '"'
end

local function encode_number(value)
  if math.type(value) == "integer" then
    return string.format("%d", value)
  end
  return string.format("%.14g", value)
end

local function sorted_keys(value)
  local keys = {}
  for key in pairs(value) do
    if type(key) ~= "string" then
      error("json: cannot encode table with non-string key", 0)
    end
    keys[#keys + 1] = key
  end
  table.sort(keys)
  return keys
end

local encode_value

-- Pretty-print padding for one level: returns (open_pad, close_pad, separator),
-- all empty leaf styles when not indenting.
local function indentation(indent, depth)
  if not indent then
    return "", "", ","
  end
  local open_pad = "\n" .. string.rep("  ", depth + 1)
  return open_pad, "\n" .. string.rep("  ", depth), "," .. open_pad
end

local function encode_array(value, indent, depth)
  local parts = {}
  for _, item in ipairs(value) do
    parts[#parts + 1] = encode_value(item, indent, depth + 1)
  end
  local open_pad, close_pad, separator = indentation(indent, depth)
  return "[" .. open_pad .. table.concat(parts, separator) .. close_pad .. "]"
end

local function encode_object(value, indent, depth)
  local keys = sorted_keys(value)
  if #keys == 0 then
    return "{}"
  end
  local parts = {}
  for _, key in ipairs(keys) do
    parts[#parts + 1] = encode_string(key)
      .. (indent and ": " or ":")
      .. encode_value(value[key], indent, depth + 1)
  end
  local open_pad, close_pad, separator = indentation(indent, depth)
  return "{" .. open_pad .. table.concat(parts, separator) .. close_pad .. "}"
end

local function encode_container(value, indent, depth)
  if #value > 0 then
    return encode_array(value, indent, depth)
  end
  return encode_object(value, indent, depth)
end

local function encode_boolean(value)
  return tostring(value)
end

local encode_by_kind = {
  string = encode_string,
  number = encode_number,
  boolean = encode_boolean,
  table = encode_container,
}

encode_value = function(value, indent, depth)
  if value == NULL then
    return "null"
  end
  local kind = type(value)
  local encoder = encode_by_kind[kind]
  if not encoder then
    error("json: cannot encode " .. kind, 0)
  end
  return encoder(value, indent, depth)
end

-- Encodes a Lua value as JSON. Object keys are sorted, so the same value always
-- produces the same text. `opts.indent` switches to two-space pretty printing.
function M.encode(value, opts)
  return encode_value(value, opts and opts.indent or false, 0)
end

return M
