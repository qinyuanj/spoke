-- Property tests for acceptance/json.lua, the JSON reader/writer used by the
-- acceptance pipeline. The round trip decode(encode(v)) == v is the contract
-- the generator metadata path depends on, and encode must be deterministic so
-- generated artifacts are stable.
--
-- Note: always require("acceptance.json") here -- that module is the stable
-- entry point even while it is being refactored.
local property = require("tests.property.support.property")
local json = require("acceptance.json")

local gen = property.gen

-- Charsets -------------------------------------------------------------------

local PRINTABLE = {}
for i = 32, 126 do
  PRINTABLE[#PRINTABLE + 1] = i -- includes " and \
end
local CONTROLS = {}
for i = 0, 31 do
  CONTROLS[#CONTROLS + 1] = i -- ends up as \n, \t, \u00xx escapes
end
local HIGH_BYTES = {}
for i = 128, 255 do
  HIGH_BYTES[#HIGH_BYTES + 1] = i -- raw non-ASCII bytes (unicode-ish)
end
local MULTIBYTE = { "é", "λ", "中", "😀", "\u{2603}" } -- real UTF-8 sequences

-- A JSON string unit: printable byte, control byte, high byte, or a full
-- multi-byte character. The empty string comes from max_len=0.
local function string_units(rng, max_len)
  local units = {}
  for _ = 1, rng:int(0, max_len) do
    local style = rng:int(1, 4)
    if style == 1 then
      units[#units + 1] = string.char(PRINTABLE[rng:int(1, #PRINTABLE)])
    elseif style == 2 then
      units[#units + 1] = string.char(CONTROLS[rng:int(1, #CONTROLS)])
    elseif style == 3 then
      units[#units + 1] = string.char(HIGH_BYTES[rng:int(1, #HIGH_BYTES)])
    else
      units[#units + 1] = MULTIBYTE[rng:int(1, #MULTIBYTE)]
    end
  end
  return units
end

local function json_string_gen(rng)
  return table.concat(string_units(rng, 16))
end

local function json_key_gen(rng)
  return table.concat(string_units(rng, 6))
end

-- Numbers: integers across the full 64-bit range plus small ones, and floats
-- with at most 10 significant decimal digits (exactly representable through
-- %.14g formatting and reparse).
local function json_integer_gen(rng)
  if rng:boolean() then
    return rng:int(-1000, 1000)
  end
  return rng:next() -- full 64-bit pattern as a signed Lua integer
end

local function json_float_gen(rng)
  if rng:boolean() then
    return rng:int(-100000000, 100000000) / 1000
  end
  return rng:int(-1000000, 1000000) / 1000000
end

local function json_leaf_gen(rng)
  local choice = rng:int(1, 6)
  if choice == 1 then
    return json.null
  elseif choice == 2 then
    return true
  elseif choice == 3 then
    return false
  elseif choice == 4 then
    return json_integer_gen(rng)
  elseif choice == 5 then
    return json_float_gen(rng)
  end
  return json_string_gen(rng)
end

-- Recursive JSON value with a depth cap so containers stay small; leaves only
-- below the cap.
local function json_value_gen(depth)
  return function(rng)
    if depth >= 4 then
      return json_leaf_gen(rng)
    end
    local choice = rng:int(1, 8)
    if choice == 1 then
      return json.null
    elseif choice == 2 then
      return true
    elseif choice == 3 then
      return false
    elseif choice == 4 then
      return json_integer_gen(rng)
    elseif choice == 5 then
      return json_float_gen(rng)
    elseif choice == 6 then
      return json_string_gen(rng)
    elseif choice == 7 then
      local out = {}
      for _ = 1, rng:int(0, 4) do
        out[#out + 1] = json_value_gen(depth + 1)(rng)
      end
      return out
    end
    local out = {}
    for _ = 1, rng:int(0, 4) do
      -- Duplicate keys are allowed: the later assignment wins, which is still
      -- a well-formed object for encode.
      out[json_key_gen(rng)] = json_value_gen(depth + 1)(rng)
    end
    return out
  end
end

-- Helpers --------------------------------------------------------------------

-- Structural equality over JSON-shaped values: numbers compare numerically
-- (1 == 1.0), null is the module's sentinel, keys compare as strings.
local function deep_equal(a, b)
  if a == b then
    return true
  end
  if type(a) ~= "table" or type(b) ~= "table" then
    return false
  end
  local count = 0
  for key, value in pairs(a) do
    count = count + 1
    if not deep_equal(value, b[key]) then
      return false
    end
  end
  for key in pairs(b) do
    count = count - 1
  end
  return count == 0
end

local function deep_copy(value)
  if value == json.null then
    return value -- sentinel: a fresh table would encode as {} instead of null
  end
  if type(value) ~= "table" then
    return value
  end
  local copy = {}
  for key, item in pairs(value) do
    copy[key] = deep_copy(item)
  end
  return copy
end

-- Properties -----------------------------------------------------------------

-- decode(encode(v)) == v for any generated JSON-representable value, in both
-- compact and indented (pretty) formatting.
property.forall("decode_encode_round_trips", { json_value_gen(0) }, function(value)
  local compact = json.encode(value)
  if not deep_equal(json.decode(compact), value) then
    return "decode(compact encode(v)) differs from v"
  end
  local pretty = json.encode(value, { indent = true })
  if not deep_equal(json.decode(pretty), value) then
    return "decode(indented encode(v)) differs from v"
  end
  return true
end)

-- Encoding is deterministic: the same value encodes to identical text on
-- repeated calls, an equal copied value encodes identically, and the indented
-- format is stable as well.
property.forall("encode_is_deterministic", { json_value_gen(0) }, function(value)
  local first = json.encode(value)
  if json.encode(value) ~= first then
    return "encode is not deterministic for the same input"
  end
  if json.encode(deep_copy(value)) ~= first then
    return "encode differs for an equal copy of the same value"
  end
  local pretty = json.encode(value, { indent = true })
  if json.encode(value, { indent = true }) ~= pretty then
    return "indented encode is not stable"
  end
  if not deep_equal(json.decode(pretty), json.decode(first)) then
    return "compact and indented encodings decode differently"
  end
  return true
end)
