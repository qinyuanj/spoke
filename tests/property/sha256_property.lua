-- Property tests for acceptance/sha256.lua (FIPS 180-4 in pure Lua 5.4).
--
-- The deterministic hex digest is what the acceptance generator bakes into
-- implementation hashes, so shape, determinism, collision-freedom (for short
-- inputs) and exact FIPS vectors are all pinned here.
local property = require("tests.property.support.property")
local sha256 = require("acceptance.sha256")

local gen = property.gen
local rng_int = gen.integer(1, 1) -- placeholder so forall has a generator

-- FIPS 180-4 / RFC 6234 known-answer vectors (computed independently with
-- Python hashlib; boundaries 55/56/64 exercise the padding switch).
local KNOWN_ANSWERS = {
  { "",
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855" },
  { "abc",
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" },
  { "spoke-lua property test",
    "00d014b269cf2c214be42ae53573e786bf968ede11931c364239d7704ce791b1" },
  { string.rep("a", 55),
    "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318" },
  { string.rep("a", 56),
    "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a" },
  { string.rep("a", 64),
    "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb" },
  { string.rep("a", 1000),
    "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3" },
}

-- The digest of any input is 64 lowercase hex characters.
property.forall("hexdigest_is_64_lowercase_hex", { gen.string(200) },
  function(input)
    local digest = sha256.hexdigest(input)
    if #digest ~= 64 then
      return string.format("digest length is %d, expected 64", #digest)
    end
    if not digest:match("^[0-9a-f]+$") then
      return "digest contains characters outside [0-9a-f]"
    end
    return true
  end)

-- Repeated calls on the same input agree.
property.forall("hexdigest_is_deterministic", { gen.string(200) },
  function(input)
    local first = sha256.hexdigest(input)
    if sha256.hexdigest(input) ~= first then
      return "repeated digests differ for the same input"
    end
    -- Interleave unrelated digests to catch state carried between calls.
    sha256.hexdigest("churn-" .. input)
    if sha256.hexdigest(input) ~= first then
      return "digest changed after hashing other inputs"
    end
    return true
  end)

-- Distinct short inputs (over a small alphabet, so they are also close in
-- edit distance) must yield distinct digests; a collision here means the
-- hash is broken, not that we found a SHA-256 collision.
local ALPHABET = "abcxyz0123456789"
local ALPHABET_BYTES = {}
for i = 1, #ALPHABET do
  ALPHABET_BYTES[i] = ALPHABET:sub(i, i)
end

local function distinct_short_strings_gen(rng)
  local seen = {}
  local strings = {}
  while #strings < 60 do
    local out = {}
    for _ = 1, rng:int(1, 8) do
      out[#out + 1] = ALPHABET_BYTES[rng:int(1, #ALPHABET_BYTES)]
    end
    local candidate = table.concat(out)
    if not seen[candidate] then
      seen[candidate] = true
      strings[#strings + 1] = candidate
    end
  end
  return strings
end

property.forall("distinct_short_inputs_have_distinct_digests",
  { distinct_short_strings_gen }, function(strings)
    local by_digest = {}
    for _, input in ipairs(strings) do
      local digest = sha256.hexdigest(input)
      if by_digest[digest] then
        return string.format("distinct inputs collided: %q and %q",
          input, by_digest[digest])
      end
      by_digest[digest] = input
    end
    return true
  end)

-- The implementation matches the standard algorithm exactly.
property.forall("matches_fips_180_4_known_answer_vectors", { rng_int },
  function()
    for _, vector in ipairs(KNOWN_ANSWERS) do
      local actual = sha256.hexdigest(vector[1])
      if actual ~= vector[2] then
        return string.format("digest mismatch for %q: got %s",
          vector[1], actual)
      end
    end
    -- All 256 byte values at once (binary input, runs the raw-byte path).
    local all_bytes = {}
    for i = 0, 255 do
      all_bytes[#all_bytes + 1] = string.char(i)
    end
    local binary = table.concat(all_bytes)
    local expected = "40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880"
    local actual = sha256.hexdigest(binary)
    if actual ~= expected then
      return "digest mismatch for bytes 0..255: got " .. actual
    end
    return true
  end)
