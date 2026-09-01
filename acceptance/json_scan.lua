-- Low-level JSON token scanning for the acceptance pipeline: failure reports,
-- whitespace skipping, and string and number token decoding. Container and
-- document assembly lives in acceptance.json_decode.
--
-- Scope: the APS JSON IR transport (see .swarmforge/tools/
-- Acceptance-Pipeline-Specification/parser-spec.md).

local M = {}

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

-- Raises a decode error carrying the 1-based line and offset of `pos`.
function M.fail(text, pos, message)
  local line = 1
  for _ in text:sub(1, pos):gmatch("\n") do
    line = line + 1
  end
  error(string.format("json: %s at line %d (offset %d)", message, line, pos), 0)
end

-- Returns the first index after a run of JSON whitespace starting at `pos`.
function M.skip_space(text, pos)
  local _, stop = text:find("^[ \t\r\n]*", pos)
  return stop + 1
end

local scan_unicode

-- Consumes one escape sequence after a lone `\` at `i`: a single-character
-- escape or a `\uXXXX` code point. Returns the decoded chunk and the index
-- after the escape.
local function scan_escape(text, i)
  local code = text:sub(i + 1, i + 1)
  local literal = unescape_of[code]
  if literal then
    return literal, i + 2
  end
  if code == "u" then
    return scan_unicode(text, i)
  end
  M.fail(text, i, "invalid escape '\\" .. code .. "'")
end

-- Recombines a `\uXXXX` high surrogate with an immediately following `\uXXXX`
-- low surrogate. `i` points just after the high surrogate's escape; returns
-- the code point and the index after the consumed escapes.
local function scan_surrogate(text, i, high)
  if text:sub(i, i + 1) ~= "\\u" then
    return high, i
  end
  local low = text:sub(i + 2, i + 5)
  if not low:match("^%x%x%x%x$") then
    return high, i
  end
  local tail = tonumber(low, 16)
  if tail < 0xDC00 or tail > 0xDFFF then
    return high, i
  end
  return 0x10000 + (high - 0xD800) * 0x400 + (tail - 0xDC00), i + 6
end

-- Decodes one `\uXXXX` escape starting at the backslash `i`; returns the code
-- point, recombined across a surrogate pair when present, and the index after
-- the escape sequence.
scan_unicode = function(text, i)
  local hex = text:sub(i + 2, i + 5)
  if not hex:match("^%x%x%x%x$") then
    M.fail(text, i, "invalid unicode escape")
  end
  local point = tonumber(hex, 16)
  local stop = i + 6
  if point >= 0xD800 and point <= 0xDBFF then
    point, stop = scan_surrogate(text, stop, point)
  end
  return utf8.char(point), stop
end

-- Decodes a string literal starting at the opening quote `pos`; returns the
-- decoded text and the index after the closing quote.
function M.decode_string(text, pos)
  local out = {}
  local i = pos + 1
  while true do
    local char = text:sub(i, i)
    if char == "" then
      M.fail(text, pos, "unterminated string")
    elseif char == '"' then
      return table.concat(out), i + 1
    elseif char == "\\" then
      local chunk
      chunk, i = scan_escape(text, i)
      out[#out + 1] = chunk
    else
      out[#out + 1] = char
      i = i + 1
    end
  end
end

-- Decodes a number literal starting at `pos`; returns the value and the index
-- after the literal.
function M.decode_number(text, pos)
  local literal = text:match("^-?[0-9.eE+-]+", pos)
  local value = literal and tonumber(literal)
  if not value then
    M.fail(text, pos, "invalid number")
  end
  return value, pos + #literal
end

return M
