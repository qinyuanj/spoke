-- Steady-state allocation benchmark for Tick-path builder reuse (#53).
-- Run from the repository root with Windows Lua 5.4:
--   lua .\tools\bench-builder-reuse.lua --check
-- Options:
--   --root=DIR    Load common.packages.* from DIR (default: current directory).
--   --samples=N   Number of measured samples per scenario (default: 7).
--   --warmup=N    Warmup iterations per sample (default: 5000).
--   --iters=N     Measured iterations per sample (default: 20000).
--   --check       Exit with an error if targets are exceeded or work counts differ.

---@type {root: string?, samples: integer, warmup: integer, iters: integer, check: boolean}
local opts = { samples = 7, warmup = 5000, iters = 20000, check = false }
for i = 1, #arg do
  local option = arg[i]
  local name, value = option:match("^%-%-([%w_]+)=(.+)$")
  if name == "root" then
    opts.root = value
  elseif name == "samples" or name == "warmup" or name == "iters" then
    local count = math.tointeger(value)
    assert(count and count > 0, option .. " requires a positive integer")
    if name == "samples" then
      opts.samples = count
    elseif name == "warmup" then
      opts.warmup = count
    else
      opts.iters = count
    end
  elseif option == "--check" then
    opts.check = true
  else
    error("unknown benchmark argument: " .. option, 0)
  end
end

if opts.root then
  local root = opts.root:gsub("/$", "")
  package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. package.path
end

local Epoch = require("common.packages.spoke.runtime.epoch")
local SpokeRuntime = require("common.packages.spoke.runtime.spoke_runtime")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local Reaction = require("common.packages.spoke.reactive.reaction")
local Trigger = require("common.packages.spoke.reactive.trigger")

-- Expected verdict: builder reuse removes per-run EpochBuilder and wrapper
-- EffectBuilder tables, so zero-dirty flush stays <= 0.01 KB/op and the 10
-- static Reaction flush stays <= 0.05 KB/op with GC stopped after warmup.
local TARGETS = {
  zero_dirty_flush = 0.01,
  ten_static_reactions = 0.05,
}

local function entry_count()
  return SpokeRuntime._entry_count
end

local function new_zero_dirty_fixture()
  local tree = SpokeTree.spawn_manual(Epoch.new("zero-dirty-root"))
  tree:flush()
  local initial_entries = entry_count()
  local function step()
    tree:flush()
  end
  local function verify(expected)
    local ticks = entry_count() - initial_entries
    assert(ticks == expected, string.format("expected %d tree ticks, got %d", expected, ticks))
    assert(not tree:has_pending(), "zero-dirty tree must have no pending epochs")
    assert(tree.fault == nil, "zero-dirty tree must not fault")
  end
  local function cleanup()
    tree:dispose()
  end
  return step, verify, cleanup
end

-- Keep per-step state in upvalues rather than globals so each call allocates nothing.
local function make_reaction_fixture()
  local trigger = Trigger.new()
  local runs = 0
  local Root = Epoch.extend("BenchReactionRoot" .. tostring(trigger), {
    init = function(_, s)
      for _ = 1, 10 do
        s:call(Reaction.new(function()
          runs = runs + 1
        end, trigger))
      end
    end,
  })
  local tree = SpokeTree.spawn_manual(Root.new())
  tree:flush()
  assert(runs == 0, "static Reactions must not run before their trigger fires")
  local function step()
    trigger:invoke()
    tree:flush()
  end
  local function verify(expected)
    assert(runs == expected * 10,
      string.format("expected %d reaction runs, got %d", expected * 10, runs))
    assert(not tree:has_pending(), "manual tree must drain all 10 reactions per op")
    assert(tree.fault == nil, "reaction tree must not fault")
  end
  local function cleanup()
    tree:dispose()
  end
  return step, verify, cleanup
end

local function measure_sample(factory, warmup, iters)
  local step, verify, cleanup = factory()
  verify(0)
  for _ = 1, warmup do
    step()
  end
  verify(warmup)
  collectgarbage("collect")
  collectgarbage("collect")
  -- Restore any Lua stack shrunk by full collection before stopping GC.
  for _ = 1, 100 do
    step()
  end
  collectgarbage("stop")
  local before_kb = collectgarbage("count")
  for _ = 1, iters do
    step()
  end
  local after_kb = collectgarbage("count")
  collectgarbage("restart")
  verify(warmup + 100 + iters)
  cleanup()
  return (after_kb - before_kb) / iters
end

local function median(sorted)
  local n = #sorted
  if n % 2 == 1 then
    return sorted[(n + 1) // 2]
  end
  return (sorted[n // 2] + sorted[n // 2 + 1]) / 2
end

local function run_scenario(name, factory)
  local values = {}
  for s = 1, opts.samples do
    values[s] = measure_sample(factory, opts.warmup, opts.iters)
  end
  local sorted = {}
  for i = 1, #values do
    sorted[i] = values[i]
  end
  table.sort(sorted)
  local med = median(sorted)
  local min_v, max_v = sorted[1], sorted[#sorted]
  print(string.format("%s: min=%.6f median=%.6f max=%.6f KB/op (%.2f bytes/op median)",
    name, min_v, med, max_v, med * 1024))
  local parts = {}
  for i, v in ipairs(values) do
    parts[i] = string.format("%.6f", v)
  end
  print("  samples KB/op: " .. table.concat(parts, ", "))
  local target = TARGETS[name]
  local pass = max_v <= target
  print(string.format("  target <= %.2f KB/op: %s (max=%.6f)",
    target, pass and "PASS" or "OVER", max_v))
  if opts.check and not pass then
    error(string.format("%s max %.6f KB/op exceeds %.2f KB/op target", name, max_v, target), 0)
  end
  return { median = med, min = min_v, max = max_v, pass = pass }
end

print(string.format("runtime=%s samples=%d warmup=%d iters=%d gc=stopped-after-full-collect root=%s",
  _VERSION, opts.samples, opts.warmup, opts.iters, opts.root or "."))
local results = {
  zero_dirty_flush = run_scenario("zero_dirty_flush", new_zero_dirty_fixture),
  ten_static_reactions = run_scenario("ten_static_reactions", make_reaction_fixture),
}
print(string.format("SUMMARY zero_dirty_flush median=%.6f range=[%.6f, %.6f] KB/op; ten_static_reactions median=%.6f range=[%.6f, %.6f] KB/op",
  results.zero_dirty_flush.median, results.zero_dirty_flush.min, results.zero_dirty_flush.max,
  results.ten_static_reactions.median, results.ten_static_reactions.min, results.ten_static_reactions.max))
