-- Guard: common/packages/spoke_eggy is the SE host layer (boundary #22, shape
-- #25). The default lane drives it with a fake Unit, and that is the point of the
-- design: behaviour() takes the Unit as an argument and the package reads no host
-- global, so the whole lifecycle contract is provable without an editor.
--
-- What the #28 teardown probe changed about this contract: turning a round off
-- fires no Destroying at all, so is_alive covers explicit destruction (including
-- the cascade) and nothing else. A real callback also cannot read the tree it was
-- hooked to -- Name is still readable there, Parent is already nil -- so the
-- package captures what it needs when it connects, never when the callback runs.

local SpokeError = require("common.packages.spoke.runtime.spoke_error")
local spoke = require("common.packages.spoke.api")

local PACKAGE = "common.packages.spoke_eggy.api"

local spoke_eggy = require(PACKAGE)

-- Unit stand-in: one Destroying signal whose Connect hands back a connection with
-- Disconnect, which is all the package is allowed to ask of the host.
local function fake_unit(name)
  local signal = { connections = {} }

  function signal:Connect(fn)
    local connection = { fn = fn, is_connected = true }
    function connection:Disconnect()
      self.is_connected = false
      self.fn = nil
    end
    self.connections[#self.connections + 1] = connection
    return connection
  end

  function signal:fire()
    for _, connection in ipairs(self.connections) do
      if connection.is_connected and connection.fn then
        connection.fn()
      end
    end
  end

  return { Name = name, Destroying = signal }, signal
end

-- The host globals an SE host layer would reach for if it forgot it was handed a
-- Unit. Loading or calling the package must touch none of them: in the editor the
-- fake Unit is the only Unit, and in this lane these names are the only sentinels.
local HOST_GLOBALS = {
  "game", "RunService", "World", "workspace",
  "EUI", "EggyAPI", "LogService", "Task", "TeleportService",
}

local function with_host_globals_spied(fn)
  local touched = {}
  local saved = {}

  for _, name in ipairs(HOST_GLOBALS) do
    saved[name] = rawget(_G, name)
    rawset(_G, name, setmetatable({}, {
      __index = function(_, key)
        touched[#touched + 1] = name .. "." .. tostring(key)
        return nil
      end,
      __call = function()
        touched[#touched + 1] = name .. "()"
      end,
    }))
  end

  local ok, error_value = pcall(fn)

  for _, name in ipairs(HOST_GLOBALS) do
    rawset(_G, name, saved[name])
  end

  return ok, error_value, touched
end

describe("spoke_eggy behaviour", function()

  it("runs init synchronously and flushes the first Auto frame before returning", function()
    local unit = fake_unit("FishingPanel")
    local init_ran = false
    local runs = 0

    local b = spoke_eggy.behaviour(unit, function(s, self)
      init_ran = true
      s:effect(function()
        runs = runs + 1
      end)
    end)

    assert.is_true(init_ran)
    assert.are.equal(1, runs)
    assert.is_false(b.root.is_detached)
    b:dispose()
  end)

  it("names the tree after the Unit, and falls back when the host has no name", function()
    local named = fake_unit("FishingPanel")
    local b = spoke_eggy.behaviour(named, function() end)
    assert.are.equal("FishingPanel:SpokeTree", b.root.name)
    b:dispose()

    -- options.name wins over the Unit: client Units may report an empty Name
    -- (#28), so the caller needs a way to name the tree itself.
    local renamed = fake_unit("FishingPanel")
    local named_option = spoke_eggy.behaviour(renamed, function() end, { name = "ScorePanel" })
    assert.are.equal("ScorePanel:SpokeTree", named_option.root.name)
    named_option:dispose()

    local anonymous = fake_unit("")
    local fallback = spoke_eggy.behaviour(anonymous, function() end)
    assert.are.equal("SpokeBehaviour:SpokeTree", fallback.root.name)
    fallback:dispose()
  end)

  it("exports services and the default logger before init runs", function()
    local unit = fake_unit("Panel")
    local found_logger, logger_value
    local found_extra, extra_value

    local b = spoke_eggy.behaviour(unit, function(s, self)
      found_logger, logger_value = s:try_import("logger")
      found_extra, extra_value = s:try_import("roster")
    end, { services = { roster = "shared" } })

    assert.is_true(found_logger)
    assert.are.equal("function", type(logger_value.error))
    assert.is_true(found_extra)
    assert.are.equal("shared", extra_value)
    b:dispose()
  end)

  it("flips is_alive false while the tree is still mounted, then detaches it", function()
    local unit, signal = fake_unit("Panel")
    local seen = {}
    local handle

    handle = spoke_eggy.behaviour(unit, function(s, self)
      -- The block's own builder, not the one init received: an init builder
      -- is sealed the moment init returns.
      s:effect(function(tick)
        local alive = tick:d(self.is_alive)
        -- Not "handle and handle.root.is_detached or nil": a false middle
        -- operand would collapse to nil and hide the observation.
        local detached = nil
        if handle ~= nil then
          detached = handle.root.is_detached
        end
        seen[#seen + 1] = { alive = alive, detached = detached }
      end)
    end)

    assert.are.equal(1, #seen)
    assert.is_true(seen[1].alive)
    assert.is_nil(seen[1].detached)

    signal:fire()

    -- The flip is the only "you are being torn down" hook the dying tree can
    -- see, so an effect watching it gets one last run with the tree attached.
    assert.are.equal(2, #seen)
    assert.is_false(seen[2].alive)
    assert.is_false(seen[2].detached)

    assert.is_false(handle.is_alive:now())
    assert.is_true(handle.root.is_detached)
    assert.is_false(signal.connections[1].is_connected)
  end)

  it("keeps a faulted init out of the host and reports it on the tree", function()
    local unit = fake_unit("Broken")
    local logged = {}

    local ok, b = pcall(spoke_eggy.behaviour, unit, function(s, self)
      error("boom-init")
    end, {
      logger = {
        error = function(_, text)
          logged[#logged + 1] = text
        end,
      },
    })

    assert.is_true(ok)
    assert.is_not_nil(b)
    assert.is_not_nil(b.root.fault)
    assert.are.equal(1, #logged)
    assert.is_truthy(logged[1]:find("boom-init", 1, true))

    b:dispose()
    assert.is_true(b.root.is_detached)
  end)

  it("forwards the default logger back to SpokeError.log under the tree name", function()
    local unit = fake_unit("Broken")
    local captured = {}
    local previous = SpokeError.log

    SpokeError.log = function(message)
      captured[#captured + 1] = message
    end

    local ok, b = pcall(spoke_eggy.behaviour, unit, function()
      error("boom-init")
    end)

    SpokeError.log = previous

    assert.is_true(ok)
    assert.are.equal(1, #captured)
    assert.are.equal(1, captured[1]:find("[Broken:SpokeTree]", 1, true))
    b:dispose()
  end)

  it("disposes idempotently and drops the Destroying connection", function()
    local unit, signal = fake_unit("Panel")
    local b = spoke_eggy.behaviour(unit, function() end)
    local connection = signal.connections[1]

    b:dispose()

    assert.is_false(connection.is_connected)
    assert.is_false(b.is_alive:now())
    assert.is_true(b.root.is_detached)

    b:dispose()
    signal:fire()

    assert.is_true(b.root.is_detached)
    assert.is_false(b.is_alive:now())
  end)

  it("defers a dispose asked for inside init until the tree is attached", function()
    local unit, signal = fake_unit("Panel")

    local b = spoke_eggy.behaviour(unit, function(s, self)
      -- root is nil for the whole of init, exactly as upstream has root == null
      -- there, so dispose has nothing to detach yet.
      assert.is_nil(self.root)
      self:dispose()
    end)

    assert.is_true(b.root.is_detached)
    assert.is_false(b.is_alive:now())
    assert.are.equal(0, #signal.connections)
  end)

  it("rejects a Unit that has no Destroying signal", function()
    local ok, message = pcall(spoke_eggy.behaviour, {}, function() end)
    assert.is_false(ok)
    assert.is_truthy(tostring(message):find("Destroying", 1, true))
  end)

  it("accepts a Destroying signal that is not a Lua table", function()
    -- SE documents the Signal protocol, not its Lua representation. A full
    -- userdata with Connect exercises the same duck-typed boundary without
    -- pretending the fake Unit's table shape is part of the host contract.
    local signal = assert(io.tmpfile())
    local original_metatable = debug.getmetatable(signal)
    local connection = { is_connected = true }

    function connection:Disconnect()
      self.is_connected = false
    end

    debug.setmetatable(signal, {
      __index = {
        Connect = function(_, fn)
          connection.fn = fn
          return connection
        end,
      },
    })

    local ok, b = pcall(spoke_eggy.behaviour, { Destroying = signal }, function() end)
    debug.setmetatable(signal, original_metatable)
    signal:close()

    assert.is_true(ok, tostring(b))
    assert.are.equal("function", type(connection.fn))
    connection.fn()
    assert.is_true(b.root.is_detached)
    assert.is_false(connection.is_connected)
  end)

  it("loads and runs without reading a host global", function()
    local unit, signal = fake_unit("Panel")
    local handle

    local ok, error_value, touched = with_host_globals_spied(function()
      package.loaded[PACKAGE] = nil
      local fresh = require(PACKAGE)
      handle = fresh.behaviour(unit, function(s, self)
        s:effect(function(tick)
          tick:d(self.is_alive)
        end)
      end)
      signal:fire()
    end)

    assert.is_true(ok, tostring(error_value))
    assert.are.same({}, touched)
    assert.is_true(handle.root.is_detached)
  end)

  it("honours logger supplied through options.services when options.logger is absent", function()
    local unit = fake_unit("Broken")
    local service_logged = {}

    local b = spoke_eggy.behaviour(unit, function()
      error("service-logger-boom")
    end, {
      services = {
        logger = {
          error = function(_, text)
            service_logged[#service_logged + 1] = text
          end,
        },
      },
    })

    assert.are.equal(1, #service_logged)
    assert.is_truthy(service_logged[1]:find("service-logger-boom", 1, true))
    b:dispose()
  end)

  it("connect binds a host Signal and disconnects on rerun and dispose", function()
    local unit = fake_unit("Panel")
    local _, heartbeat = fake_unit("Heartbeat")
    local gate = spoke.State.new(1)
    local ticks = 0

    local b = spoke_eggy.behaviour(unit, function(s)
      s:effect(function(es)
        local _ = es:d(gate)
        spoke_eggy.connect(es, heartbeat, function()
          ticks = ticks + 1
        end)
      end)
    end)

    assert.are.equal(1, #heartbeat.connections)
    assert.is_true(heartbeat.connections[1].is_connected)

    heartbeat:fire()
    assert.are.equal(1, ticks)

    gate:set(2)
    assert.are.equal(2, #heartbeat.connections)
    assert.is_false(heartbeat.connections[1].is_connected)
    assert.is_true(heartbeat.connections[2].is_connected)

    heartbeat:fire()
    assert.are.equal(2, ticks)

    b:dispose()
    assert.is_false(heartbeat.connections[2].is_connected)
    heartbeat:fire()
    assert.are.equal(2, ticks)
  end)

  it("connect rejects a sealed builder without touching the host Signal", function()
    local unit = fake_unit("Panel")
    local _, heartbeat = fake_unit("Heartbeat")
    local escaped
    local b = spoke_eggy.behaviour(unit, function(s)
      escaped = s
    end)

    assert.has_error(function()
      spoke_eggy.connect(escaped, heartbeat, function() end)
    end)
    assert.are.equal(0, #heartbeat.connections)
    b:dispose()
  end)

end)
