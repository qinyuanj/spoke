-- Minimal JSON reader/writer for the acceptance pipeline.
--
-- Scope: the APS JSON IR transport (see .swarmforge/tools/
-- Acceptance-Pipeline-Specification/parser-spec.md) and generator metadata.
-- It is deliberately small: the IR contains only objects, arrays, strings and
-- numbers. Encoding sorts object keys so generated output is deterministic.

local M = {}

-- Distinct value for JSON null, so a null inside an array does not truncate it.
M.null = setmetatable({}, { __tostring = function() return "null" end })

local escape_of = {
  ['"'] = '\\"',
  ["\\"] = "\\\\",
  ["\b"] = "\\b",
  ["\f"] = "\\f",
  ["\n"] = "\\n",
  ["\r"] = "\\r",
  ["\t"] = "\\t",
}

local unescape_of = {
  ['"'] = '"',
  ["\\"] = "\\",
  ["/"] = "/",
  b = "\b",
  f = "\f",
  n = "\n",
  r = "\r",
  t = "\t",
}

-- Decoding -------------------------------------------------------------------

local function fail(text, pos, message)
  local line = 1
  for _ in text:sub(1, pos):gmatch("\n") do
    line = line + 1
  end
  error(string.format("json: %s at line %d (offset %d)", message, line, pos), 0)
end

local function skip_space(text, pos)
  local _, stop = text:find("^[ \t\r\n]*", pos)
  return stop + 1
end

local decode_value

local function decode_string(text, pos)
  local out = {}
  local i = pos + 1
  while true do
    local char = text:sub(i, i)
    if char == "" then
      fail(text, pos, "unterminated string")
    elseif char == '"' then
      return table.concat(out), i + 1
    elseif char == "\\" then
      local code = text:sub(i + 1, i + 1)
      local literal = unescape_of[code]
      if literal then
        out[#out + 1] = literal
        i = i + 2
      elseif code == "u" then
        local hex = text:sub(i + 2, i + 5)
        if not hex:match("^%x%x%x%x$") then
          fail(text, i, "invalid unicode escape")
        end
        local point = tonumber(hex, 16)
        i = i + 6
        -- Recombine a surrogate pair so astral characters survive the trip.
        if point >= 0xD800 and point <= 0xDBFF then
          local low = text:sub(i + 2, i + 5)
          if text:sub(i, i + 1) == "\\u" and low:match("^%x%x%x%x$") then
            local tail = tonumber(low, 16)
            if tail >= 0xDC00 and tail <= 0xDFFF then
              point = 0x10000 + (point - 0xD800) * 0x400 + (tail - 0xDC00)
              i = i + 6
            end
          end
        end
        out[#out + 1] = utf8.char(point)
      else
        fail(text, i, "invalid escape '\\" .. code .. "'")
      end
    else
      out[#out + 1] = char
      i = i + 1
    end
  end
end

local function decode_number(text, pos)
  local literal = text:match("^-?[0-9.eE+-]+", pos)
  local value = literal and tonumber(literal)
  if not value then
    fail(text, pos, "invalid number")
  end
  return value, pos + #literal
end

local function decode_array(text, pos)
  local out = {}
  local i = skip_space(text, pos + 1)
  if text:sub(i, i) == "]" then
    return out, i + 1
  end
  while true do
    local value
    value, i = decode_value(text, i)
    out[#out + 1] = value
    i = skip_space(text, i)
    local char = text:sub(i, i)
    if char == "]" then
      return out, i + 1
    elseif char ~= "," then
      fail(text, i, "expected ',' or ']'")
    end
    i = skip_space(text, i + 1)
  end
end

local function decode_object(text, pos)
  local out = {}
  local i = skip_space(text, pos + 1)
  if text:sub(i, i) == "}" then
    return out, i + 1
  end
  while true do
    if text:sub(i, i) ~= '"' then
      fail(text, i, "expected object key")
    end
    local key
    key, i = decode_string(text, i)
    i = skip_space(text, i)
    if text:sub(i, i) ~= ":" then
      fail(text, i, "expected ':'")
    end
    i = skip_space(text, i + 1)
    local value
    value, i = decode_value(text, i)
    out[key] = value
    i = skip_space(text, i)
    local char = text:sub(i, i)
    if char == "}" then
      return out, i + 1
    elseif char ~= "," then
      fail(text, i, "expected ',' or '}'")
    end
    i = skip_space(text, i + 1)
  end
end

function decode_value(text, pos)
  local char = text:sub(pos, pos)
  if char == "{" then
    return decode_object(text, pos)
  elseif char == "[" then
    return decode_array(text, pos)
  elseif char == '"' then
    return decode_string(text, pos)
  elseif text:sub(pos, pos + 3) == "true" then
    return true, pos + 4
  elseif text:sub(pos, pos + 4) == "false" then
    return false, pos + 5
  elseif text:sub(pos, pos + 3) == "null" then
    return M.null, pos + 4
  elseif char:match("^[-0-9]$") then
    return decode_number(text, pos)
  end
  fail(text, pos, "unexpected character '" .. char .. "'")
end

-- Decodes a JSON document into Lua values. Objects become tables keyed by
-- string, arrays become sequences, and null becomes `M.null`.
function M.decode(text)
  if type(text) ~= "string" then
    error("json: decode expects a string", 0)
  end
  local pos = skip_space(text, 1)
  local value, stop = decode_value(text, pos)
  stop = skip_space(text, stop)
  if stop <= #text then
    fail(text, stop, "trailing content")
  end
  return value
end

-- Encoding -------------------------------------------------------------------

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

local function encode_value(value, indent, depth)
  if value == M.null then
    return "null"
  end
  local kind = type(value)
  if kind == "string" then
    return encode_string(value)
  elseif kind == "number" then
    return encode_number(value)
  elseif kind == "boolean" then
    return tostring(value)
  elseif kind ~= "table" then
    error("json: cannot encode " .. kind, 0)
  end

  local open_pad, close_pad, separator = "", "", ","
  if indent then
    open_pad = "\n" .. string.rep("  ", depth + 1)
    close_pad = "\n" .. string.rep("  ", depth)
    separator = "," .. open_pad
  end

  local parts = {}
  if #value > 0 then
    for _, item in ipairs(value) do
      parts[#parts + 1] = encode_value(item, indent, depth + 1)
    end
    return "[" .. open_pad .. table.concat(parts, separator) .. close_pad .. "]"
  end

  local keys = sorted_keys(value)
  if #keys == 0 then
    return "{}"
  end
  for _, key in ipairs(keys) do
    parts[#parts + 1] = encode_string(key)
      .. (indent and ": " or ":")
      .. encode_value(value[key], indent, depth + 1)
  end
  return "{" .. open_pad .. table.concat(parts, separator) .. close_pad .. "}"
end

-- Encodes a Lua value as JSON. Object keys are sorted, so the same value always
-- produces the same text. `opts.indent` switches to two-space pretty printing.
function M.encode(value, opts)
  return encode_value(value, opts and opts.indent or false, 0)
end

return M
