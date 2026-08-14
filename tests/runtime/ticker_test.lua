local lu = require("luaunit")
local Epoch = require("src.spoke.runtime.epoch")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local Ticker = require("src.spoke.runtime.ticker")

TestTicker = {}

function TestTicker.test_pending_epochs_are_delivered_in_coordinate_order()
  local events = {}
  local Child = Epoch.extend("Child", {
    constructor = function(self, label)
      self.label = label
    end,
    init = function(self)
      return function()
        events[#events + 1] = self.label
      end
    end,
  })
  local Root = Epoch.extend("Root", {
    init = function(_, s)
      s:call(Child.new("Child", "first"))
      s:call(Child.new("Child", "second"))
      return function()
        events[#events + 1] = "root"
      end
    end,
  })

  local tree = SpokeTree.spawn_manual(Root.new())
  tree:flush()

  lu.assertEquals(events, { "first", "second", "root" })
end

function TestTicker.test_pause_keeps_pending_work_until_resume()
  local ports
  local ticks = 0
  local ManagedRoot = Epoch.extend("ManagedRoot", {
    init = function()
      return function()
        ticks = ticks + 1
      end
    end,
  })
  local ManagedTicker = Ticker.extend("ManagedTicker", {
    bootstrap = function(self, s)
      ports = s:ports()
      s:on_tick(function(ctx)
        ctx:tick_next()
      end)
      return ManagedRoot.new()
    end,
  })
  local Root = Epoch.extend("Root", {
    init = function(_, s)
      s:call(ManagedTicker.new())
    end,
  })

  local tree = SpokeTree.spawn_manual(Root.new())
  ports:pause()
  tree:flush()
  lu.assertEquals(ticks, 0)
  lu.assertTrue(ports:has_pending())

  ports:resume()
  tree:flush()
  lu.assertEquals(ticks, 1)
end

function TestTicker.test_on_tick_is_sealed_after_bootstrap()
  local ports
  local ManagedTicker = Ticker.extend("ManagedTicker", {
    bootstrap = function(_, s)
      ports = s:ports()
      s:on_tick(function() end)
      return Epoch.new()
    end,
  })

  local Root = Epoch.extend("Root", {
    init = function(_, s)
      s:call(ManagedTicker.new())
    end,
  })
  local tree = SpokeTree.spawn_manual(Root.new())
  lu.assertNotNil(tree)
  lu.assertError(function()
    ports:on_tick(function() end)
  end)
end

function TestTicker.test_ticker_builder_cannot_mutate_during_child_init()
  local add_on_tick
  local mutation_allowed
  local Guarded = Ticker.extend("Guarded", {
    bootstrap = function(_, s)
      add_on_tick = function()
        s:on_tick(function() end)
      end
      s:call(Epoch.extend("Child", {
        init = function()
          mutation_allowed = pcall(add_on_tick)
        end,
      }).new())
      return Epoch.new()
    end,
  })

  SpokeTree.spawn_manual(Guarded.new())

  lu.assertFalse(mutation_allowed)
end

function TestTicker.test_custom_ticker_can_contain_a_child_fault()
  local ticks = 0
  local ports
  local Faulty = Epoch.extend("Faulty", {
    init = function()
      return function()
        ticks = ticks + 1
        error("contained-boom")
      end
    end,
  })
  local Boundary = Ticker.extend("Boundary", {
    bootstrap = function(_, s)
      ports = s:ports()
      s:on_tick(function(context)
        local ok = pcall(function()
          while ports:has_pending() do
            context:tick_next()
          end
        end)
        if not ok then
          ports:pause()
        end
      end)
      return Faulty.new()
    end,
  })
  local Root = Epoch.extend("Root", {
    init = function(_, s)
      s:call(Boundary.new())
    end,
  })

  local tree = SpokeTree.spawn_manual(Root.new())
  tree:flush()

  lu.assertEquals(ticks, 1)
  lu.assertNil(tree.fault)
end

function TestTicker.test_ticker_faults_when_on_tick_neither_advances_nor_pauses()
  local Idle = Ticker.extend("Idle", {
    bootstrap = function(_, s)
      s:on_tick(function() end)
      return Epoch.new()
    end,
  })

  local tree = SpokeTree.spawn_manual(Idle.new())
  tree:flush()

  lu.assertNotNil(tree.fault)
end

function TestTicker.test_pending_order_survives_packed_depth_and_width_overflow()
  local deep_events = {}
  local deep_ports = {}
  local function chain(level)
    return Epoch.extend("Node" .. level, {
      init = function(_, s)
        deep_ports[level] = s:ports()
        if level < 23 then
          s:call(chain(level + 1))
        end
        return function()
          deep_events[#deep_events + 1] = level
        end
      end,
    }).new()
  end
  local DeepTicker = Ticker.extend("DeepTicker", {
    bootstrap = function(_, s)
      local ports = s:ports()
      s:on_tick(function(context)
        while ports:has_pending() do
          context:tick_next()
        end
      end)
      return chain(0)
    end,
  })

  local deep_tree = SpokeTree.spawn_manual(DeepTicker.new())
  deep_tree:flush()
  lu.assertEquals(#deep_events, 24)
  lu.assertEquals(deep_events[1], 23)
  lu.assertEquals(deep_events[24], 0)

  local wide_events = {}
  local Child = Epoch.extend("Child", {
    constructor = function(self, index)
      self.index = index
    end,
    init = function(self)
      return function()
        wide_events[#wide_events + 1] = self.index
      end
    end,
  })
  local WideTicker = Ticker.extend("WideTicker", {
    bootstrap = function(_, s)
      local ports = s:ports()
      s:on_tick(function(context)
        while ports:has_pending() do
          context:tick_next()
        end
      end)
      return Epoch.extend("WideRoot", {
        init = function(_, root_s)
          for index = 1, 300 do
            root_s:call(Child.new("Child", index))
          end
        end,
      }).new()
    end,
  })

  local wide_tree = SpokeTree.spawn_manual(WideTicker.new())
  wide_tree:flush()
  lu.assertEquals(#wide_events, 300)
  lu.assertEquals(wide_events[1], 1)
  lu.assertEquals(wide_events[300], 300)
end
