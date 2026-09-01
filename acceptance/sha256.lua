-- SHA-256 (FIPS 180-4) in pure Lua 5.4.
--
-- The acceptance generator needs a deterministic digest for
-- `implementation_hash`; hashing in-process keeps generation free of external
-- command dependencies. 32-bit words are held in Lua integers and masked after
-- every operation.

local M = {}

local MASK = 0xFFFFFFFF

local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
  0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
  0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
  0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
  0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
  0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
  0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
  0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
  0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function rotr(word, bits)
  return ((word >> bits) | (word << (32 - bits))) & MASK
end

local function pad(message)
  local length = #message
  local zeros = (55 - length) % 64
  return message
    .. "\128"
    .. string.rep("\0", zeros)
    .. string.pack(">I8", length * 8)
end

local function compress(state, block, offset)
  local w = {}
  for i = 1, 16 do
    w[i] = string.unpack(">I4", block, offset + (i - 1) * 4)
  end
  for i = 17, 64 do
    local s0 = rotr(w[i - 15], 7) ~ rotr(w[i - 15], 18) ~ (w[i - 15] >> 3)
    local s1 = rotr(w[i - 2], 17) ~ rotr(w[i - 2], 19) ~ (w[i - 2] >> 10)
    w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & MASK
  end

  local a, b, c, d, e, f, g, h =
    state[1], state[2], state[3], state[4], state[5], state[6], state[7], state[8]

  for i = 1, 64 do
    local s1 = rotr(e, 6) ~ rotr(e, 11) ~ rotr(e, 25)
    local ch = (e & f) ~ ((~e & MASK) & g)
    local temp1 = (h + s1 + ch + K[i] + w[i]) & MASK
    local s0 = rotr(a, 2) ~ rotr(a, 13) ~ rotr(a, 22)
    local maj = (a & b) ~ (a & c) ~ (b & c)
    local temp2 = (s0 + maj) & MASK

    h, g, f, e = g, f, e, (d + temp1) & MASK
    d, c, b, a = c, b, a, (temp1 + temp2) & MASK
  end

  state[1] = (state[1] + a) & MASK
  state[2] = (state[2] + b) & MASK
  state[3] = (state[3] + c) & MASK
  state[4] = (state[4] + d) & MASK
  state[5] = (state[5] + e) & MASK
  state[6] = (state[6] + f) & MASK
  state[7] = (state[7] + g) & MASK
  state[8] = (state[8] + h) & MASK
end

-- Returns the lowercase hex SHA-256 digest of a byte string.
function M.hexdigest(message)
  if type(message) ~= "string" then
    error("sha256: hexdigest expects a string", 0)
  end

  local state = {
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  }

  local padded = pad(message)
  for offset = 1, #padded, 64 do
    compress(state, padded, offset)
  end

  local out = {}
  for i = 1, 8 do
    out[i] = string.format("%08x", state[i])
  end
  return table.concat(out)
end

return M
