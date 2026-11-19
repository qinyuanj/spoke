-- SE sandbox lane: the library must load and run with the SE global set installed.
--
-- docs/research/eggy-u5-lua-runtime.md records what the host keeps: io / os /
-- package / debug are removed, setmetatable refuses __mode and __gc, and require
-- only reaches the script project. This lane reproduces that global set around a
-- cold load of common.packages.spoke.api and drives a tree under it, so "spoke
-- loads in SE" is something the suite proves instead of something prose claims.
--
-- Run it with `busted --run=sandbox` (see .busted). The default lane never opens
-- the window: this file name stays outside the default pattern.

local PREFIX = "common.packages.spoke"
local REMOVED = { "io", "os", "package", "debug" }

local PUBLIC = {
  "Epoch", "Ticker", "SpokeTree", "Dock", "LambdaEpoch", "SpokeHandle",
  "Trigger", "State", "Effect", "Reaction", "Memo", "Phase", "EffectBuilder",
}

local function is_spoke_module(name)
  return name == PREFIX or name:sub(1, #PREFIX + 1) == PREFIX .. "."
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

local function enter()
  local saved = {
    require = rawget(_G, "require"),
    setmetatable = rawget(_G, "setmetatable"),
    globals = {},
  }
  local real_require = saved.require
  local real_setmetatable = saved.setmetatable

  rawset(_G, "require", function(name)
    if not is_spoke_module(name) then
      error("SE sandbox: require('" .. tostring(name) .. "') leaves " .. PREFIX, 2)
    end
    return real_require(name)
  end)

  rawset(_G, "setmetatable", function(target, mt)
    if type(mt) == "table" then
      if mt.__mode ~= nil then
        error("SE sandbox: setmetatable refuses __mode", 2)
      end
      if mt.__gc ~= nil then
        error("SE sandbox: setmetatable refuses __gc", 2)
      end
    end
    return real_setmetatable(target, mt)
  end)

  for _, name in ipairs(REMOVED) do
    saved.globals[name] = rawget(_G, name)
    rawset(_G, name, nil)
  end

  return saved
end

local function leave(saved)
  for _, name in ipairs(REMOVED) do
    rawset(_G, name, saved.globals[name])
  end
  rawset(_G, "require", saved.require)
  rawset(_G, "setmetatable", saved.setmetatable)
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
  local real_print = rawget(_G, "print")
  rawset(_G, "print", function(...)
    local parts = {}
    for i = 1, select("#", ...) do
      parts[i] = tostring((select(i, ...)))
    end
    logged[#logged + 1] = table.concat(parts, "\t")
  end)
  local ok, err = pcall(fn)
  rawset(_G, "print", real_print)
  return ok, err, logged
end

describe("SE sandbox lane", function()

  before_each(function()
    forget_spoke()
    for _, name in ipairs(REMOVED) do
      assert.is_not_nil(rawget(_G, name), name .. " must be present before the window opens")
    end
  end)

  after_each(function()
    for _, name in ipairs(REMOVED) do
      assert.is_not_nil(rawget(_G, name), name .. " must be restored after the window closes")
    end
  end)

  it("installs the window it claims to install", function()
    local probe = under_se(function()
      local absent = {}
      for _, name in ipairs(REMOVED) do
        absent[name] = rawget(_G, name)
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
    assert.is_false(probe.weak_ok, "setmetatable must refuse __mode")
    assert.is_false(probe.gc_ok, "setmetatable must refuse __gc")
    assert.are.same(42, probe.answer, "ordinary metatables must keep working")
  end)

  it("cold-loads the facade", function()
    local probe = under_se(function()
      local spoke = require(PREFIX .. ".api")
      local kinds = { facade = type(spoke) }
      for _, name in ipairs(PUBLIC) do
        kinds[name] = type(spoke[name])
      end
      return kinds
    end)

    assert.are.same("table", probe.facade)
    for _, name in ipairs(PUBLIC) do
      assert.are.same("table", probe[name], name .. " missing from the facade")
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

end)
