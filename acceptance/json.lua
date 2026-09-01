-- Minimal JSON reader/writer for the acceptance pipeline.
--
-- Scope: the APS JSON IR transport (see .swarmforge/tools/
-- Acceptance-Pipeline-Specification/parser-spec.md) and generator metadata.
-- It is deliberately small: the IR contains only objects, arrays, strings and
-- numbers. Encoding sorts object keys so generated output is deterministic.
--
-- Facade over acceptance.json_decode and acceptance.json_encode so existing
-- `require("acceptance.json")` callers keep the same module shape.

local decode = require("acceptance.json_decode")
local encode = require("acceptance.json_encode")

local M = {
  null = decode.null,
  decode = decode.decode,
  encode = encode.encode,
}

return M
