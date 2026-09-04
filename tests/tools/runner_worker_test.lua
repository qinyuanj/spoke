-- Public runner-worker seam tests.
--
-- The worker translates one APS mutation job into one acceptance4lua runner
-- invocation and one protocol outcome. The acceptance4lua runner is an
-- external tool boundary, so these tests inject that adapter and assert the
-- observable protocol result rather than its implementation.

local lu = require("luaunit")
local worker = require("tools.acceptance_cli.runner_worker")

local function job()
  return {
    id = "m1",
    feature_json = "tmp/mutations/m1/feature.json",
    generated_dir = "tmp/generated",
    work_dir = "tmp/mutations/m1",
    timeout = "30s",
  }
end

TestRunnerWorker = {}

function TestRunnerWorker.test_passed_acceptance_is_a_test_success_response()
  local seen_path, seen_options
  local response = worker.run_job(job(), {
    lua_bin = "lua5.4",
    lua_path = "tool-path",
    runner = {
      run_generated = function(path, options)
        seen_path, seen_options = path, options
        return { passed = true, output = "ok", error = "", duration = 3 }
      end,
    },
  })

  lu.assertEquals(seen_path, "tmp/generated/feature_acceptance_spec.lua")
  lu.assertEquals(seen_options.feature_json, "tmp/mutations/m1/feature.json")
  lu.assertEquals(seen_options.lua_bin, "lua5.4")
  lu.assertEquals(seen_options.lua_path, "tool-path")
  lu.assertEquals(response, {
    id = "m1",
    outcome = "test_success",
    output = "ok",
    error = "",
    duration = 3,
  })
end

function TestRunnerWorker.test_failed_acceptance_is_a_test_failure_response()
  local response = worker.run_job(job(), {
    runner = {
      run_generated = function()
        return { passed = false, output = "assertion failed", error = "", duration = 4 }
      end,
    },
  })

  lu.assertEquals(response.outcome, "test_failure")
  lu.assertEquals(response.output, "assertion failed")
  lu.assertEquals(response.error, "")
  lu.assertEquals(response.duration, 4)
end

function TestRunnerWorker.test_runner_infrastructure_error_is_not_a_test_failure()
  local response = worker.run_job(job(), {
    runner = {
      run_generated = function()
        return { passed = false, output = "launcher output", error = "lua unavailable", duration = 5 }
      end,
    },
  })

  lu.assertEquals(response.outcome, "infrastructure_error")
  lu.assertEquals(response.output, "launcher output")
  lu.assertEquals(response.error, "lua unavailable")
  lu.assertEquals(response.duration, 5)
end

function TestRunnerWorker.test_invalid_job_is_an_infrastructure_error_with_its_id()
  local response = worker.run_job({ id = "m2", generated_dir = "tmp/generated" }, {
    runner = { run_generated = function() error("must not run") end },
  })

  lu.assertEquals(response.id, "m2")
  lu.assertEquals(response.outcome, "infrastructure_error")
  lu.assertStrContains(response.error, "feature_json")
end

function TestRunnerWorker.test_job_without_an_id_is_rejected()
  local response = worker.run_job({
    feature_json = "feature.json",
    generated_dir = "generated",
  }, { runner = { run_generated = function() error("must not run") end } })

  lu.assertEquals(response.outcome, "infrastructure_error")
  lu.assertStrContains(response.error, "id")
end

function TestRunnerWorker.test_invalid_json_reports_the_decoder_error()
  local response = worker.process_line("broken", {
    json = {
      decode = function()
        return nil, "expected object"
      end,
    },
  })

  lu.assertEquals(response.outcome, "infrastructure_error")
  lu.assertStrContains(response.error, "expected object")
end

function TestRunnerWorker.test_stream_emits_one_result_for_each_input_line()
  local lines = { "first", "second" }
  local input = {
    lines = function()
      local index = 0
      return function()
        index = index + 1
        return lines[index]
      end
    end,
  }
  local output = { chunks = {} }
  function output:write(value, newline)
    self.chunks[#self.chunks + 1] = value .. (newline or "")
  end
  function output:flush() end

  local json = {
    decode = function(line)
      return { id = line, feature_json = line .. ".json", generated_dir = "generated" }
    end,
    encode_compact = function(response)
      return response.id .. ":" .. response.outcome
    end,
  }
  local deps = {
    json = json,
    runner = {
      run_generated = function(_, options)
        return {
          passed = options.feature_json == "first.json",
          output = "",
          error = "",
          duration = 1,
        }
      end,
    },
  }

  lu.assertTrue(worker.run_stream(input, output, deps))
  lu.assertEquals(output.chunks, { "first:test_success\n", "second:test_failure\n" })
end
