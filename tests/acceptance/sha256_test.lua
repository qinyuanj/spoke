-- Unit tests for the pure-Lua SHA-256 used by the acceptance generator's
-- implementation_hash. Vectors are the FIPS 180-4 examples plus two lengths
-- that cross the 64-byte block and padding boundaries.
local lu = require("luaunit")
local sha256 = require("acceptance.sha256")

TestAcceptanceSha256 = {}

function TestAcceptanceSha256.test_empty_string()
  lu.assertEquals(sha256.hexdigest(""),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
end

function TestAcceptanceSha256.test_abc()
  lu.assertEquals(sha256.hexdigest("abc"),
    "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
end

function TestAcceptanceSha256.test_two_block_message()
  lu.assertEquals(
    sha256.hexdigest("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
end

function TestAcceptanceSha256.test_sentence()
  lu.assertEquals(sha256.hexdigest("The quick brown fox jumps over the lazy dog"),
    "d7a8fbb307d7809469ca9abcb0082e4f8d5651e46d3cdb762d02d0bf37c9e592")
end

function TestAcceptanceSha256.test_multi_block_message()
  lu.assertEquals(sha256.hexdigest(string.rep("x", 200)),
    "aa20c23e3201834050679e1d88941b9a6fed0557c9a705cb2c315e2e63fd486d")
end

function TestAcceptanceSha256.test_digest_is_stable_across_calls()
  lu.assertEquals(sha256.hexdigest("spoke"), sha256.hexdigest("spoke"))
end

function TestAcceptanceSha256.test_single_bit_change_changes_digest()
  lu.assertNotEquals(sha256.hexdigest("spoke"), sha256.hexdigest("spoke "))
end

function TestAcceptanceSha256.test_handles_bytes_above_ascii()
  lu.assertEquals(#sha256.hexdigest("蛋仔"), 64)
end
