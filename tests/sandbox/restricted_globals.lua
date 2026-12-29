-- SE sandbox lane: the library must load and run with the SE global set installed.
--
-- docs/research/eggy-u5-lua-runtime.md records what the host keeps: io / os /
-- package / debug are removed, setmetatable refuses __gc but permits measured
-- __mode weak tables (docs/research/se-sandbox-probe-evidence.md), and require
-- only reaches the script project. This lane reproduces that global set around a
-- cold load of common.packages.spoke.api and drives a tree under it, so "spoke
-- loads in SE" is something the suite proves instead of something prose claims.
--
-- Run it with `busted --run=sandbox` (see .busted). The default lane never opens
-- the window: this file name stays outside the default pattern.

local PREFIX = "common.packages.spoke"
local HOST_PREFIX = "common.packages.spoke_eggy"
local REMOVED = { "io", "os", "package", "debug", "rawget", "rawset", "rawequal" }

local PUBLIC_TABLES = {
  "Epoch", "Ticker", "SpokeTree", "Dock", "LambdaEpoch", "SpokeHandle",
  "Trigger", "State", "Effect", "Reaction", "Memo", "Phase", "EffectBuilder",
}
local PUBLIC_FUNCTIONS = { "batch" }

local function matches_prefix(name, prefix)
  return name == prefix or name:sub(1, #prefix + 1) == prefix .. "."
end

local function is_spoke_module(name)
  return matches_prefix(name, PREFIX) or matches_prefix(name, HOST_PREFIX)
end

-- Each test pays a cold load: the point of the lane is that the modules survive
-- being *loaded* under the restricted globals, not that they were already
-- resident when the window opened.
local function forget_spoke()
  for name in pairs(package.loaded) do
    if is_spoke_module(name) then
      package.loaded[name] = nil
    end
  end
end

local real_rawget = rawget
local real_rawset = rawset

local function enter()
  local saved = {
    require = real_rawget(_G, "require"),
    setmetatable = real_rawget(_G, "setmetatable"),
    globals = {},
  }
  local real_require = saved.require
  local real_setmetatable = saved.setmetatable

  real_rawset(_G, "require", function(name)
    if not is_spoke_module(name) then
      error("SE sandbox: require('" .. tostring(name) .. "') leaves " .. PREFIX, 2)
    end
    return real_require(name)
  end)

  real_rawset(_G, "setmetatable", function(target, mt)
    if type(mt) == "table" and mt.__gc ~= nil then
      error("SE sandbox: setmetatable refuses __gc", 2)
    end
    return real_setmetatable(target, mt)
  end)

  for _, name in ipairs(REMOVED) do
    saved.globals[name] = real_rawget(_G, name)
    real_rawset(_G, name, nil)
  end

  return saved
end

local function leave(saved)
  for _, name in ipairs(REMOVED) do
    real_rawset(_G, name, saved.globals[name])
  end
  real_rawset(_G, "require", saved.require)
  real_rawset(_G, "setmetatable", saved.setmetatable)
end

-- Only the code under test runs inside the window: assertions stay outside,
-- because luassert is host code and has no business running with the host
-- libraries removed. `fn` collects what the assertions need and returns it.
local function under_se(fn)
  local saved = enter()
  local ok, result = pcall(fn)
  leave(saved)
  if not ok then
    error(result, 0)
  end
  return result
end

-- SpokeError.log writes through `print`; capture it so a wrapped fault does not
-- land in the middle of the busted report.
local function with_captured_print(fn)
  local logged = {}
  local real_print = real_rawget(_G, "print")
  real_rawset(_G, "print", function(...)
    local parts = {}
    for i = 1, select("#", ...) do
      parts[i] = tostring((select(i, ...)))
    end
    logged[#logged + 1] = table.concat(parts, "\t")
  end)
  local ok, err = pcall(fn)
  real_rawset(_G, "print", real_print)
  return ok, err, logged
end

describe("SE sandbox lane", function()

  before_each(function()
    forget_spoke()
    for _, name in ipairs(REMOVED) do
      assert.is_not_nil(real_rawget(_G, name), name .. " must be present before the window opens")
    end
  end)

  after_each(function()
    for _, name in ipairs(REMOVED) do
      assert.is_not_nil(real_rawget(_G, name), name .. " must be restored after the window closes")
    end
  end)

  it("installs the window it claims to install", function()
    local probe = under_se(function()
      local absent = {}
      for _, name in ipairs(REMOVED) do
        absent[name] = real_rawget(_G, name)
      end
      local ordinary = setmetatable({}, { __index = { answer = 42 } })
      return {
        absent = absent,
        require_outside_ok = pcall(require, "busted.core"),
        weak_ok = pcall(setmetatable, {}, { __mode = "k" }),
        gc_ok = pcall(setmetatable, {}, { __gc = function() end }),
        answer = ordinary.answer,
      }
    end)

    for _, name in ipairs(REMOVED) do
      assert.is_nil(probe.absent[name], name .. " must be gone inside the window")
    end
    assert.is_false(probe.require_outside_ok, "require must not reach outside " .. PREFIX)
    assert.is_true(probe.weak_ok, "measured SE permits __mode weak tables")
    assert.is_false(probe.gc_ok, "setmetatable must refuse __gc")
    assert.are.same(42, probe.answer, "ordinary metatables must keep working")
  end)

  it("cold-loads the facade", function()
    local probe = under_se(function()
      local spoke = require(PREFIX .. ".api")
      local kinds = { facade = type(spoke), runtime_hidden = spoke.SpokeRuntime == nil }
      for _, name in ipairs(PUBLIC_TABLES) do
        kinds[name] = type(spoke[name])
      end
      for _, name in ipairs(PUBLIC_FUNCTIONS) do
        kinds[name] = type(spoke[name])
      end
      return kinds
    end)

    assert.are.same("table", probe.facade)
    assert.is_true(probe.runtime_hidden, "SpokeRuntime must stay hidden")
    for _, name in ipairs(PUBLIC_TABLES) do
      assert.are.same("table", probe[name], name .. " missing from the facade")
    end
    for _, name in ipairs(PUBLIC_FUNCTIONS) do
      assert.are.same("function", probe[name], name .. " missing from the facade")
    end
  end)

  it("flushes an auto tree inline on a state change", function()
    local probe = under_se(function()
      local spoke = require(PREFIX .. ".api")
      local source = spoke.State.new(0)
      local readings = {}
      local tree = spoke.SpokeTree.spawn(spoke.Effect.new("reader", function(s)
        readings[#readings + 1] = s:d(source)
      end))

      local at_spawn = readings[#readings]
      source:set(7)
      local at_change = readings[#readings]
      tree:dispose()
      return { at_spawn = at_spawn, at_change = at_change }
    end)

    assert.are.same(0, probe.at_spawn, "spawn must flush the auto tree inline")
    assert.are.same(7, probe.at_change, "a state change must flush the auto tree inline")
  end)

  it("keeps a manual tree inert until it is driven", function()
    local probe = under_se(function()
      local spoke = require(PREFIX .. ".api")
      local ticks = 0
      local tree = spoke.SpokeTree.spawn_manual(spoke.LambdaEpoch.new("root", function()
        return function()
          ticks = ticks + 1
        end
      end))

      local at_spawn = ticks
      tree:tick()
      local at_tick = ticks
      tree:flush()
      local at_flush = ticks
      tree:dispose()
      return { at_spawn = at_spawn, at_tick = at_tick, at_flush = at_flush }
    end)

    assert.are.same(0, probe.at_spawn, "a manual tree must not run on spawn")
    assert.are.same(1, probe.at_tick)
    assert.are.same(1, probe.at_flush, "flushing with nothing pending must not re-run")
  end)

  it("wraps a tree fault with no debug library and no escape to the host", function()
    local probe = under_se(function()
      local spoke = require(PREFIX .. ".api")
      local tree
      local ok, err, logged = with_captured_print(function()
        local Root = spoke.Epoch.extend("Root", {
          init = function()
            return function()
              error("tick-boom")
            end
          end,
        })
        tree = spoke.SpokeTree.spawn(Root.new())
      end)

      local cause = tree and tree.fault and tostring(tree.fault.cause) or nil
      if tree then
        tree:dispose()
      end
      return { ok = ok, err = tostring(err), cause = cause, logged = #logged }
    end)

    assert.is_true(probe.ok, "a tick fault must not escape to the host: " .. probe.err)
    assert.is_truthy(probe.cause, "the fault must be recorded on the tree")
    assert.is_truthy((probe.cause or ""):find("tick-boom", 1, true))
    assert.is_true(probe.logged > 0, "SpokeError.log must still emit with debug removed")
  end)

  it("rolls back a failed bootstrap transaction without host globals", function()
    local probe = under_se(function()
      local spoke = require(PREFIX .. ".api")
      local disposed = 0
      local tree, err, count
      local ok, _, logged = with_captured_print(function()
        local Root = spoke.Epoch.extend("Root", {
          init = function(_, s)
            s:use({ dispose = function() disposed = disposed + 1 end })
            error("sandbox-init-boom")
          end,
        })
        local function capture(...)
          count = select("#", ...)
          tree, err = ...
        end
        capture(spoke.SpokeTree.create({
          root = Root.new(),
          options = { rollback_on_error = true },
        }))
      end)
      return {
        ok = ok,
        count = count,
        same_err = err == (tree and tree.fault),
        tree_detached = tree and tree.is_detached,
        main_detached = tree and tree.main.is_detached,
        disposed = disposed,
        logged = #logged,
      }
    end)

    assert.is_true(probe.ok)
    assert.are.same(2, probe.count)
    assert.is_true(probe.same_err)
    assert.is_true(probe.tree_detached)
    assert.is_true(probe.main_detached)
    assert.are.same(1, probe.disposed)
    assert.is_true(probe.logged > 0)
  end)

  it("cold-loads spoke_eggy and drives behaviour lifecycle in the sandbox", function()
    local probe = under_se(function()
      local spoke_eggy = require(HOST_PREFIX .. ".api")
      local destroy_fn
      local destroyed_conn_disconnected = false
      local tick_disconnected = false
      local seen = {}
      local unit = {
        Name = "SandboxUnit",
        Destroying = {
          Connect = function(_, fn)
            destroy_fn = fn
            return {
              Disconnect = function()
                destroyed_conn_disconnected = true
              end,
            }
          end,
        },
      }
      local tick_signal = {
        Connect = function(_, _)
          return {
            Disconnect = function()
              tick_disconnected = true
            end,
          }
        end,
      }
      local b = spoke_eggy.behaviour(unit, function(s, self)
        spoke_eggy.connect(s, tick_signal, function() end)
        s:effect(function(es)
          seen[#seen + 1] = es:d(self.is_alive)
        end)
      end)
      destroy_fn()
      return {
        seen = seen,
        detached = b.root.is_detached,
        destroyed_conn_disconnected = destroyed_conn_disconnected,
        tick_disconnected = tick_disconnected,
      }
    end)

    assert.are.same({ true, false }, probe.seen)
    assert.is_true(probe.detached)
    assert.is_true(probe.destroyed_conn_disconnected)
    assert.is_true(probe.tick_disconnected)
  end)

  it("executes lazy builder and dock factories on a cold sandbox load", function()
    local probe = under_se(function()
      local spoke = require(PREFIX .. ".api")
      local source = spoke.State.new(2)
      local gate = spoke.State.new(false)
      local reaction_seen = {}
      local phase_events = {}
      local dock_seen = {}
      local memo_ref
      local ok, err, logged = with_captured_print(function()
        local tree = spoke.SpokeTree.spawn(spoke.Effect.new("root", function(s)
          memo_ref = s:memo(function(m)
            return m:d(source) * 3
          end)
          s:reaction(function(rs)
            reaction_seen[#reaction_seen + 1] = rs:d(memo_ref)
          end, memo_ref)
          s:phase(gate, function(ps)
            phase_events[#phase_events + 1] = "mount"
            ps:on_cleanup(function()
              phase_events[#phase_events + 1] = "unmount"
            end)
          end)
          local dock = s:dock()
          dock:effect("slot", function(ds)
            dock_seen[#dock_seen + 1] = ds:d(source)
          end)
          s:log("sandbox-log")
        end))
        source:set(5)
        gate:set(true)
        gate:set(false)
        tree:dispose()
      end)
      return {
        ok = ok,
        err = tostring(err),
        memo_now = memo_ref and memo_ref:now() or nil,
        reaction_seen = reaction_seen,
        phase_events = phase_events,
        dock_seen = dock_seen,
        logged = #logged,
      }
    end)

    assert.is_true(probe.ok, probe.err)
    assert.are.same(15, probe.memo_now)
    assert.are.same({ 6, 15 }, probe.reaction_seen)
    assert.are.same({ "mount", "unmount" }, probe.phase_events)
    assert.are.same({ 2, 5 }, probe.dock_seen)
    assert.is_true(probe.logged > 0)
  end)

end)
