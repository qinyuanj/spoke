-- Unit tests for the acceptance entrypoint generator.
local lu = require("luaunit")
local generator = require("acceptance.generator")
local json = require("acceptance.json")

local WORKDIR = "tmp/generator_test"

local SAMPLE_IR = json.encode({
  name = "Reactive core",
  background = { { keyword = "Given", text = "a spoke tree", parameters = {} } },
  scenarios = {
    {
      name = "state updates",
      steps = { { keyword = "Then", text = "the value is <result>", parameters = { "result" } } },
      examples = { { result = "7" } },
    },
  },
}, { indent = true })

local function write_file(path, text)
  local handle = assert(io.open(path, "wb"))
  handle:write(text)
  handle:close()
end

local function read_file(path)
  local handle = io.open(path, "rb")
  if not handle then
    return nil
  end
  local text = handle:read("a")
  handle:close()
  return text
end

local function fresh_dir(name)
  local path = WORKDIR .. "/" .. name
  os.execute("rm -rf " .. path)
  os.execute("mkdir -p " .. path)
  return path
end

local function generate_sample(name, ir_text)
  local dir = fresh_dir(name)
  local ir_path = dir .. "/reactive_core.json"
  write_file(ir_path, ir_text or SAMPLE_IR)
  local out_dir = dir .. "/generated"
  local metadata, err = generator.generate(ir_path, out_dir)
  return metadata, err, out_dir, ir_path
end

TestAcceptanceGeneratorNames = {}

function TestAcceptanceGeneratorNames.test_metadata_name_from_feature_path()
  lu.assertEquals(generator.metadata_name("features/Hunt The Wumpus.feature"),
    "features-hunt-the-wumpus-feature.json")
end

function TestAcceptanceGeneratorNames.test_metadata_name_from_nested_feature_path()
  lu.assertEquals(generator.metadata_name("features/orders/Cancel Order.feature"),
    "features-orders-cancel-order-feature.json")
end

function TestAcceptanceGeneratorNames.test_metadata_name_lowercases_and_trims_hyphens()
  lu.assertEquals(generator.metadata_name("Features/API v2/Happy Path.feature"),
    "features-api-v2-happy-path-feature.json")
end

function TestAcceptanceGeneratorNames.test_feature_path_is_derived_from_the_ir_stem()
  lu.assertEquals(generator.feature_path("build/acceptance/ir/reactive_core.json"),
    "features/reactive_core.feature")
end

function TestAcceptanceGeneratorNames.test_generated_test_name_from_ir_path()
  lu.assertEquals(generator.generated_name("build/acceptance/ir/reactive_core.json"),
    "features-reactive-core-feature_acceptance_test.lua")
end

TestAcceptanceGeneratorOutput = {}

function TestAcceptanceGeneratorOutput.test_writes_generated_test_and_metadata()
  local metadata, err, out_dir = generate_sample("writes")

  lu.assertNil(err)
  lu.assertNotNil(read_file(out_dir .. "/features-reactive-core-feature_acceptance_test.lua"))
  lu.assertNotNil(read_file(out_dir .. "/metadata/features-reactive-core-feature.json"))
  lu.assertEquals(metadata.schema_version, 1)
end

function TestAcceptanceGeneratorOutput.test_metadata_records_paths_and_hash_scope()
  local metadata, _, out_dir, ir_path = generate_sample("metadata")
  local written = json.decode(read_file(out_dir .. "/metadata/features-reactive-core-feature.json"))

  lu.assertEquals(written.feature_path, "features/reactive_core.feature")
  lu.assertEquals(written.ir_path, ir_path)
  lu.assertEquals(written.hash_scope, "generated_files")
  lu.assertEquals(written.generated_files,
    { out_dir .. "/features-reactive-core-feature_acceptance_test.lua" })
  lu.assertEquals(written.implementation_hash, metadata.implementation_hash)
end

function TestAcceptanceGeneratorOutput.test_implementation_hash_is_a_sha256()
  local metadata = generate_sample("hash")
  lu.assertStrMatches(metadata.implementation_hash, "sha256:%x%x%x%x%x%x%x%x.*")
  lu.assertEquals(#metadata.implementation_hash, #"sha256:" + 64)
end

function TestAcceptanceGeneratorOutput.test_generation_is_deterministic_for_fixed_ir()
  local _, _, first = generate_sample("determinism_a")
  local _, _, second = generate_sample("determinism_b")

  lu.assertEquals(
    read_file(first .. "/features-reactive-core-feature_acceptance_test.lua"),
    read_file(second .. "/features-reactive-core-feature_acceptance_test.lua"))
end

function TestAcceptanceGeneratorOutput.test_hash_ignores_the_output_directory()
  local first = generate_sample("hash_dir_a")
  local second = generate_sample("hash_dir_b")

  lu.assertEquals(first.implementation_hash, second.implementation_hash)
end

function TestAcceptanceGeneratorOutput.test_hash_changes_when_the_ir_changes()
  local baseline = generate_sample("hash_base")
  local changed = generate_sample("hash_changed", SAMPLE_IR:gsub('"7"', '"8"'))

  lu.assertNotEquals(baseline.implementation_hash, changed.implementation_hash)
end

function TestAcceptanceGeneratorOutput.test_generated_test_embeds_the_ir()
  local _, _, out_dir = generate_sample("embeds")
  local generated = read_file(out_dir .. "/features-reactive-core-feature_acceptance_test.lua")

  lu.assertStrContains(generated, '"Reactive core"')
  lu.assertStrContains(generated, "the value is <result>")
end

function TestAcceptanceGeneratorOutput.test_generated_test_does_not_read_the_feature_file()
  local _, _, out_dir = generate_sample("no_feature_read")
  local generated = read_file(out_dir .. "/features-reactive-core-feature_acceptance_test.lua")

  lu.assertNil(generated:find("%.feature\""))
  lu.assertNil(generated:find("gherkin"))
end

function TestAcceptanceGeneratorOutput.test_generated_test_loads_and_exposes_a_run_function()
  local _, _, out_dir = generate_sample("loadable")
  local chunk = assert(loadfile(out_dir .. "/features-reactive-core-feature_acceptance_test.lua"))
  local entrypoint = chunk()

  lu.assertEquals(entrypoint.feature, "Reactive core")
  lu.assertIsFunction(entrypoint.run)
end

function TestAcceptanceGeneratorOutput.test_embedding_survives_long_bracket_sequences()
  local tricky = json.encode({
    name = "Bracket ]] and ]==] text",
    background = {},
    scenarios = { { name = "s", steps = {}, examples = {} } },
  }, { indent = true })
  local _, err, out_dir = generate_sample("brackets", tricky)

  lu.assertNil(err)
  local chunk = assert(loadfile(out_dir .. "/features-reactive-core-feature_acceptance_test.lua"))
  lu.assertEquals(chunk().feature, "Bracket ]] and ]==] text")
end

TestAcceptanceGeneratorErrors = {}

function TestAcceptanceGeneratorErrors.test_missing_ir_file_reports_an_error()
  local metadata, err = generator.generate("tmp/generator_test/does_not_exist.json", WORKDIR .. "/out")

  lu.assertNil(metadata)
  lu.assertStrContains(err, "does_not_exist.json")
end

function TestAcceptanceGeneratorErrors.test_malformed_ir_reports_an_error()
  local dir = fresh_dir("malformed")
  write_file(dir .. "/broken.json", "{not json")

  local metadata, err = generator.generate(dir .. "/broken.json", dir .. "/generated")

  lu.assertNil(metadata)
  lu.assertStrContains(err, "json")
end

function TestAcceptanceGeneratorErrors.test_ir_without_feature_name_reports_an_error()
  local dir = fresh_dir("nameless")
  write_file(dir .. "/nameless.json", '{"scenarios": []}')

  local metadata, err = generator.generate(dir .. "/nameless.json", dir .. "/generated")

  lu.assertNil(metadata)
  lu.assertStrContains(err, "feature name")
end

function TestAcceptanceGeneratorErrors.test_empty_feature_name_reports_an_error()
  local dir = fresh_dir("empty_name")
  write_file(dir .. "/empty.json", '{"name": "", "scenarios": []}')

  local metadata, err = generator.generate(dir .. "/empty.json", dir .. "/generated")

  lu.assertNil(metadata)
  lu.assertStrContains(err, "feature name")
end

function TestAcceptanceGeneratorErrors.test_unwritable_output_reports_an_error()
  local dir = fresh_dir("unwritable")
  write_file(dir .. "/source.json", SAMPLE_IR)
  write_file(dir .. "/blocked", "a regular file blocks the output directory")

  local metadata, err = generator.generate(dir .. "/source.json", dir .. "/blocked")

  lu.assertNil(metadata)
  lu.assertStrContains(err, "cannot write")
end
