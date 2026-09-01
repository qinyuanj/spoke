-- Unit tests for the acceptance JSON reader/writer (APS IR transport).
local lu = require("luaunit")
local json = require("acceptance.json")

TestAcceptanceJsonDecode = {}

function TestAcceptanceJsonDecode.test_decode_empty_object()
  lu.assertEquals(json.decode("{}"), {})
end

function TestAcceptanceJsonDecode.test_decode_flat_object_of_strings()
  local value = json.decode('{"name": "Feature name", "keyword": "Given"}')
  lu.assertEquals(value.name, "Feature name")
  lu.assertEquals(value.keyword, "Given")
end

function TestAcceptanceJsonDecode.test_decode_nested_ir_shape()
  local text = [[
  {
    "name": "Reactive core",
    "background": [{"keyword": "Given", "text": "a spoke tree", "parameters": []}],
    "scenarios": [
      {
        "name": "state updates",
        "steps": [{"keyword": "Then", "text": "the result is <result>", "parameters": ["result"]}],
        "examples": [{"result": "7"}]
      }
    ]
  }
  ]]
  local ir = json.decode(text)

  lu.assertEquals(ir.name, "Reactive core")
  lu.assertEquals(#ir.background, 1)
  lu.assertEquals(ir.background[1].text, "a spoke tree")
  lu.assertEquals(ir.scenarios[1].steps[1].parameters[1], "result")
  lu.assertEquals(ir.scenarios[1].examples[1].result, "7")
end

function TestAcceptanceJsonDecode.test_decode_empty_array()
  lu.assertEquals(json.decode("[]"), {})
end

function TestAcceptanceJsonDecode.test_decode_numbers()
  lu.assertEquals(json.decode("[1, -2, 3.5, 1e2]"), { 1, -2, 3.5, 100 })
end

function TestAcceptanceJsonDecode.test_decode_booleans_and_null()
  local value = json.decode('[true, false, null]')
  lu.assertEquals(value[1], true)
  lu.assertEquals(value[2], false)
  lu.assertEquals(value[3], json.null)
end

function TestAcceptanceJsonDecode.test_decode_string_escapes()
  lu.assertEquals(json.decode([["a\"b\\c\/d\ne\tf"]]), 'a"b\\c/d\ne\tf')
end

function TestAcceptanceJsonDecode.test_decode_unicode_escape()
  lu.assertEquals(json.decode([["\u0041\u00e9"]]), "A\u{e9}")
end

function TestAcceptanceJsonDecode.test_decode_rejects_invalid_unicode_escape()
  lu.assertErrorMsgContains("invalid unicode escape", json.decode, [["\u00zz"]])
end

function TestAcceptanceJsonDecode.test_decode_rejects_invalid_escape()
  lu.assertErrorMsgContains("invalid escape", json.decode, [["\q"]])
end

function TestAcceptanceJsonDecode.test_decode_recombines_surrogate_pairs()
  lu.assertEquals(json.decode([["\uD83D\uDE00"]]), "\u{1F600}")
end

function TestAcceptanceJsonDecode.test_decode_keeps_a_lone_high_surrogate()
  lu.assertEquals(json.decode([["\uD83D"]]), utf8.char(0xD83D))
end

function TestAcceptanceJsonDecode.test_decode_keeps_a_high_surrogate_before_a_non_escape()
  lu.assertEquals(json.decode([["\uD83Dxyz"]]), utf8.char(0xD83D) .. "xyz")
end

function TestAcceptanceJsonDecode.test_decode_keeps_a_high_surrogate_before_a_non_low_escape()
  lu.assertEquals(json.decode([["\uD83D\u0000"]]), utf8.char(0xD83D) .. "\0")
end

function TestAcceptanceJsonDecode.test_decode_ignores_surrounding_whitespace()
  lu.assertEquals(json.decode("  \n {\"a\": 1} \t "), { a = 1 })
end

function TestAcceptanceJsonDecode.test_decode_rejects_trailing_content()
  lu.assertErrorMsgContains("trailing", json.decode, "{} {}")
end

function TestAcceptanceJsonDecode.test_decode_rejects_unterminated_string()
  lu.assertErrorMsgContains("unterminated string", json.decode, '"abc')
end

function TestAcceptanceJsonDecode.test_decode_rejects_missing_colon()
  lu.assertErrorMsgContains("expected ':'", json.decode, '{"a" 1}')
end

function TestAcceptanceJsonDecode.test_decode_rejects_unexpected_token()
  lu.assertErrorMsgContains("unexpected", json.decode, "@")
end

function TestAcceptanceJsonDecode.test_decode_rejects_invalid_number()
  lu.assertErrorMsgContains("invalid number", json.decode, "[1e]")
end

function TestAcceptanceJsonDecode.test_decode_rejects_missing_array_separator()
  lu.assertErrorMsgContains("expected ',' or ']'", json.decode, "[1 2]")
end

function TestAcceptanceJsonDecode.test_decode_rejects_missing_object_separator()
  lu.assertErrorMsgContains("expected ',' or '}'", json.decode, '{"a":1 "b":2}')
end

function TestAcceptanceJsonDecode.test_decode_rejects_non_string_input()
  lu.assertErrorMsgContains("decode expects a string", json.decode, 42)
end

TestAcceptanceJsonEncode = {}

function TestAcceptanceJsonEncode.test_encode_string_escapes()
  lu.assertEquals(json.encode('a"b\\c\nd'), [["a\"b\\c\nd"]])
end

function TestAcceptanceJsonEncode.test_encode_integer_has_no_decimal_point()
  lu.assertEquals(json.encode(1), "1")
end

function TestAcceptanceJsonEncode.test_encode_float_uses_shortest_form()
  lu.assertEquals(json.encode(1.5), "1.5")
end

function TestAcceptanceJsonEncode.test_encode_rejects_non_string_keys()
  lu.assertErrorMsgContains("non-string key", json.encode, { [true] = 1 })
end

function TestAcceptanceJsonEncode.test_encode_array()
  lu.assertEquals(json.encode({ "a", "b" }), '["a","b"]')
end

function TestAcceptanceJsonEncode.test_encode_object_sorts_keys_for_determinism()
  lu.assertEquals(json.encode({ b = 2, a = 1 }), '{"a":1,"b":2}')
end

function TestAcceptanceJsonEncode.test_encode_empty_table_is_object()
  lu.assertEquals(json.encode({}), "{}")
end

function TestAcceptanceJsonEncode.test_encode_booleans_and_null()
  lu.assertEquals(json.encode({ true, false, json.null }), "[true,false,null]")
end

function TestAcceptanceJsonEncode.test_encode_indented_object_is_stable()
  local text = json.encode({ schema_version = 1, files = { "a", "b" } }, { indent = true })
  lu.assertEquals(text, table.concat({
    "{",
    '  "files": [',
    '    "a",',
    '    "b"',
    "  ],",
    '  "schema_version": 1',
    "}",
  }, "\n"))
end

function TestAcceptanceJsonEncode.test_encode_round_trips_decoded_ir()
  local original = '{"a":["1","2"],"b":{"c":"d"}}'
  lu.assertEquals(json.encode(json.decode(original)), original)
end

function TestAcceptanceJsonEncode.test_encode_rejects_function()
  lu.assertErrorMsgContains("cannot encode", json.encode, print)
end
