-- Acceptance entrypoint generator: turns APS JSON IR into a thin executable
-- test entry point plus its metadata file.
--
-- Contract: .swarmforge/tools/Acceptance-Pipeline-Specification/
-- acceptance-generator.md. Generated entry points embed their IR, never read
-- the source feature file, and delegate every step to the acceptance runtime
-- and the project step handlers.
--
-- Path convention: IR for `features/<stem>.feature` is written to
-- `<ir-dir>/<stem>.json`, so the feature path is recoverable from the IR stem.

local json = require("acceptance.json")
local render = require("acceptance.generator_render")

local M = {}

local function slug(path)
  return (path:lower():gsub("[^a-z0-9]+", "-"):gsub("^%-+", ""):gsub("%-+$", ""))
end

local function stem(path)
  return (path:gsub(".*/", ""):gsub("%.[^.]*$", ""))
end

-- Metadata file name for a feature path: lowercase, every run of non-alphanumeric
-- characters becomes one hyphen, leading and trailing hyphens are trimmed.
function M.metadata_name(feature_path)
  return slug(feature_path) .. ".json"
end

-- Feature path represented by an IR file, by the path convention above.
function M.feature_path(ir_path)
  return "features/" .. stem(ir_path) .. ".feature"
end

-- File name of the generated entry point for an IR file.
function M.generated_name(ir_path)
  return slug(M.feature_path(ir_path)) .. "_acceptance_test.lua"
end

local function read_file(path)
  local handle, err = io.open(path, "rb")
  if not handle then
    return nil, err or ("cannot read " .. path)
  end
  local text = handle:read("a")
  handle:close()
  return text
end

local function write_file(path, text)
  local handle, err = io.open(path, "wb")
  if not handle then
    return nil, err or ("cannot write " .. path)
  end
  handle:write(text)
  handle:close()
  return true
end

local function has_name(ir)
  return type(ir.name) == "string" and ir.name ~= ""
end

-- Loads and parses the IR document. Returns the IR text and decoded IR, or nil
-- plus a diagnostic message.
local function load_ir(ir_path)
  local ir_text, read_err = read_file(ir_path)
  if not ir_text then
    return nil, string.format("cannot read IR %s: %s", ir_path, read_err)
  end

  local ok, ir = pcall(json.decode, ir_text)
  if not ok then
    return nil, string.format("cannot parse IR %s: %s", ir_path, tostring(ir))
  end
  if not has_name(ir) then
    return nil, string.format("IR %s has no feature name", ir_path)
  end
  return ir_text, ir
end

local function metadata_of(ir_path, generated_path, generated_text)
  return {
    schema_version = 1,
    feature_path = M.feature_path(ir_path),
    ir_path = ir_path,
    implementation_hash = render.implementation_hash({
      [render.basename(generated_path)] = generated_text,
    }),
    hash_scope = "generated_files",
    generated_files = { generated_path },
  }
end

-- Writes the generated entry point and its metadata file; returns nil plus a
-- diagnostic when either write fails.
local function write_outputs(generated_path, metadata_path, metadata, generated_text)
  local written, write_err = write_file(generated_path, generated_text)
  if not written then
    return nil, string.format("cannot write %s: %s", generated_path, write_err)
  end
  written, write_err = write_file(metadata_path, json.encode(metadata, { indent = true }) .. "\n")
  if not written then
    return nil, string.format("cannot write %s: %s", metadata_path, write_err)
  end
  return true
end

-- Generates the entry point and metadata for one IR file. Returns the metadata
-- table, or nil plus a diagnostic message.
function M.generate(ir_path, out_dir)
  local ir_text, ir = load_ir(ir_path)
  if not ir_text then
    return nil, ir
  end

  local generated_path = out_dir .. "/" .. M.generated_name(ir_path)
  local metadata_path = out_dir .. "/metadata/" .. M.metadata_name(M.feature_path(ir_path))
  local generated_text = render.render(ir.name, ir_text)

  local metadata = metadata_of(ir_path, generated_path, generated_text)

  os.execute(string.format("mkdir -p '%s/metadata'", out_dir))

  local ok, write_err = write_outputs(generated_path, metadata_path, metadata, generated_text)
  if not ok then
    return nil, write_err
  end

  return metadata
end

return M
