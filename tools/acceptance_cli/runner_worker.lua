-- Persistent APS runner-worker adapter for spoke-lua.
--
-- The acceptance4lua mutator sends one JSON job per line. This module keeps
-- the protocol translation small and delegates test execution to the
-- acceptance4lua runner. `run_job` is the public seam used by the unit tests;
-- the command-line entry point only supplies the production dependencies and
-- drives the stream.

local M = {}

local GENERATED_ENTRYPOINT = "feature_acceptance_spec.lua"

local function join_path(base, child)
  local normalized = tostring(base or ""):gsub("\\", "/"):gsub("/+$", "")
  if normalized == "" then
    return child
  end
  return normalized .. "/" .. child
end

local function response(job, outcome, output, error_text, duration)
  return {
    id = job and job.id,
    outcome = outcome,
    output = tostring(output or ""),
    error = tostring(error_text or ""),
    duration = tonumber(duration) or 0,
  }
end

local function infrastructure_error(job, message)
  return response(job, "infrastructure_error", "", message, 0)
end

local function required_string(job, key)
  if type(job) ~= "table" then
    return nil, "runner worker job must be a JSON object"
  end
  local value = job[key]
  if type(value) ~= "string" or value == "" then
    return nil, "runner worker job requires " .. key
  end
  return value
end

function M.generated_path(job)
  local generated_dir, err = required_string(job, "generated_dir")
  if generated_dir == nil then
    return nil, err
  end
  return join_path(generated_dir, GENERATED_ENTRYPOINT)
end

-- Run one decoded APS job. The injected runner is the only external seam;
-- production callers use acceptance4lua.runner and tests provide a small
-- adapter that returns the same result shape.
function M.run_job(job, deps)
  deps = deps or {}
  if type(job) ~= "table" then
    return infrastructure_error(nil, "runner worker job must be a JSON object")
  end

  local id, id_err = required_string(job, "id")
  if id == nil then
    return infrastructure_error(job, id_err)
  end

  local feature_json, feature_err = required_string(job, "feature_json")
  if feature_json == nil then
    return infrastructure_error(job, feature_err)
  end

  local generated_path, generated_err = M.generated_path(job)
  if generated_path == nil then
    return infrastructure_error(job, generated_err)
  end

  local runner = deps.runner
  if type(runner) ~= "table" or type(runner.run_generated) ~= "function" then
    return infrastructure_error(job, "runner worker has no acceptance runner")
  end

  local ok, result = pcall(runner.run_generated, generated_path, {
    feature_json = feature_json,
    lua_bin = deps.lua_bin,
    lua_path = deps.lua_path,
    timeout = job.timeout,
  })
  if not ok then
    return infrastructure_error(job, "acceptance runner failed: " .. tostring(result))
  end
  if type(result) ~= "table" then
    return infrastructure_error(job, "acceptance runner returned an invalid result")
  end

  local error_text = tostring(result.error or "")
  if error_text ~= "" then
    return response(job, "infrastructure_error", result.output, error_text, result.duration)
  end
  if result.passed == true then
    return response(job, "test_success", result.output, "", result.duration)
  end
  if result.passed == false then
    return response(job, "test_failure", result.output, "", result.duration)
  end
  return infrastructure_error(job, "acceptance runner returned no test outcome")
end

function M.process_line(line, deps)
  deps = deps or {}
  local json = deps.json
  if type(json) ~= "table" or type(json.decode) ~= "function" then
    return infrastructure_error(nil, "runner worker has no JSON decoder")
  end

  local ok, job, decode_err = pcall(json.decode, line)
  if not ok then
    decode_err = job
    job = nil
  end
  if type(job) ~= "table" then
    return infrastructure_error(nil, "invalid runner worker request: " .. tostring(decode_err or job))
  end
  return M.run_job(job, deps)
end

function M.run_stream(input, output, deps)
  deps = deps or {}
  local json = deps.json
  if type(json) ~= "table" or type(json.encode_compact) ~= "function" then
    return nil, "runner worker has no JSON encoder"
  end

  for line in input:lines() do
    local result = M.process_line(line, deps)
    output:write(json.encode_compact(result), "\n")
    output:flush()
  end
  return true
end

return M
