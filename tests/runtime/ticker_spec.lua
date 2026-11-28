local Epoch = require("common.packages.spoke.runtime.epoch")
local SpokeException = require("common.packages.spoke.runtime.spoke_exception")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local Ticker = require("common.packages.spoke.runtime.ticker")

describe("Ticker", function()

  local StepTicker = Ticker.extend("StepTicker", {
    constructor = function(self, child, max_passes)
      self.child = child
      self.max_passes = max_passes
    end,
    bootstrap = function(self, s)
      if self.max_passes ~= nil then
        s:loop_guard(self.max_passes)
      end
      s:on_tick(function(context)
        context:tick_next()
      end)
      return self.child
    end,
  })

  local DrainTicker = Ticker.extend("DrainTicker", {
    constructor = function(self, child, max_passes)
      self.child = child
      self.max_passes = max_passes
    end,
    bootstrap = function(self, s)
      if self.max_passes ~= nil then
        s:loop_guard(self.max_passes)
      end
      local ports = s:ports()
      s:on_tick(function(context)
        while ports:has_pending() do
          context:tick_next()
        end
      end)
      return self.child
    end,
  })

  local SelfRetrigger = Epoch.extend("SelfRetrigger", {
    constructor = function(self, stop_after, on_tick)
      self.stop_after = stop_after
      self.on_tick = on_tick
    end,
    init = function(self, s)
      local ports = s:ports()
      local ticks = 0
      return function()
        self.on_tick()
        ticks = ticks + 1
        if ticks < self.stop_after then
          ports:request_tick()
        end
      end
    end,
  })

  local quiet_logger = { error = function() end }

  local function assert_loop_guard_fault(tree)
    assert.is_true(SpokeException.is(tree.fault))
    assert.is_truthy(tostring(tree.fault.cause):find("Exceed oscillation limit", 1, true))
    assert.is_false(tree:has_pending())
  end

  it("pending_epochs_are_delivered_in_coordinate_order", function()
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

    assert.are.same(events, { "first", "second", "root" })
  end)

  it("pause_keeps_pending_work_until_resume", function()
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
    assert.are.same(ticks, 0)
    assert.is_true(ports:has_pending())

    ports:resume()
    tree:flush()
    assert.are.same(ticks, 1)
  end)

  it("on_tick_is_sealed_after_bootstrap", function()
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
    assert.is_not_nil(tree)
    assert.has_error(function()
      ports:on_tick(function() end)
    end)
  end)

  it("ticker_builder_cannot_mutate_during_child_init", function()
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

    assert.is_false(mutation_allowed)
  end)

  it("custom_ticker_can_contain_a_child_fault", function()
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

    assert.are.same(ticks, 1)
    assert.is_nil(tree.fault)
  end)

  it("ticker_faults_when_on_tick_neither_advances_nor_pauses", function()
    local Idle = Ticker.extend("Idle", {
      bootstrap = function(_, s)
        s:on_tick(function() end)
        return Epoch.new()
      end,
    })

    local tree = SpokeTree.spawn_manual(Idle.new())
    tree:flush()

    assert.is_not_nil(tree.fault)
  end)

  it("pending_order_survives_packed_depth_and_width_overflow", function()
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
    assert.are.same(#deep_events, 24)
    assert.are.same(deep_events[1], 23)
    assert.are.same(deep_events[24], 0)

    -- #41: scrambled re-arm beyond packed depth still drains in coordinate
    -- order (upstream Ticker_TicksPending_InTreeCoordOrder_BeyondPackedDepth).
    local seed = 7
    local function rand(n)
      seed = (1103515245 * seed + 12345) % 2147483648
      return seed % n
    end
    local order = {}
    for level = 23, 0, -1 do
      order[#order + 1] = level
    end
    for i = #order, 2, -1 do
      local j = 1 + rand(i)
      order[i], order[j] = order[j], order[i]
    end
    for _, level in ipairs(order) do
      deep_ports[level]:request_tick()
    end
    deep_events = {}
    deep_tree:flush()
    local expected = {}
    for level = 23, 0, -1 do
      expected[#expected + 1] = level
    end
    assert.are.same(deep_events, expected)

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
    local expected_wide = {}
    for index = 1, 300 do
      expected_wide[index] = index
    end
    assert.are.same(wide_events, expected_wide)
  end)

-- #34: upstream isTicking spans the whole Tick frame, including the rollback
-- cleanup at the start. A cleanup that schedules a descendant during the
-- ticker's own rollback must not re-request upstream; the current pass
-- absorbs the new schedule (otherwise the ticker gets an extra idle tick).
  it("rollback_schedule_does_not_re_request_upstream", function()
    local upstream_requests = 0
    local e_ports
    local e_ticks = 0
    local t_ticks = 0
    local T

    local E = Epoch.extend("E", {
      auto_arm_tick_after_init = false,
      init = function(_, s)
        e_ports = s:ports()
        return function()
          e_ticks = e_ticks + 1
        end
      end,
    })
    local TE = Epoch.extend("TE", {
      auto_arm_tick_after_init = false,
      init = function(_, s)
        s:call(E.new())
        return nil
      end,
    })
    local ProbeTicker = Ticker.extend("ProbeTicker", {
      bootstrap = function(_, s)
        s:on_tick(function(ctx)
          ctx:tick_next()
        end)
        return TE.new()
      end,
      -- Wrap Ticker:init's closure: on the first tick, attach a tick-time
      -- cleanup to the ticker itself, so the next rollback runs it.
      init = function(self, s)
        local closure = Ticker.init(self, s)
        return function(builder)
          if not self._probe_attached then
            self._probe_attached = true
            builder:on_cleanup(function()
              e_ports:request_tick()
            end)
          end
          return closure(builder)
        end
      end,
    })
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        T = s:call(ProbeTicker.new())
      end,
    })

    local tree = SpokeTree.spawn_manual(Root.new())
    local orig_upstream = T._request_upstream
    T._request_upstream = function(self, ...)
      upstream_requests = upstream_requests + 1
      return orig_upstream(self, ...)
    end
    local orig_tick_block = T._tick_block
    T._tick_block = function(builder)
      t_ticks = t_ticks + 1
      return orig_tick_block(builder)
    end

    T:_request_tick()  -- initial driver: auto-arm is off, schedule T directly
    tree:flush()  -- tick 1 attaches the cleanup
    assert.are.same(t_ticks, 1, "flush 1: single tick")
    assert.are.same(e_ticks, 0, "E not armed, must not tick yet")

    T:_request_tick()  -- direct driver, outside any tick
    assert.are.same(upstream_requests, 0, "T's own request does not go upstream")

    local upstream_before = upstream_requests
    local ticks_before = t_ticks
    tree:flush()  -- tick 2: rollback runs the cleanup -> schedules E
    assert.are.same(upstream_requests, upstream_before,
      "rollback-phase schedule must not re-request upstream")
    assert.are.same(t_ticks, ticks_before + 1,
      "T ticks exactly once: the schedule was absorbed")
    assert.are.same(e_ticks, 1, "E ticked by the absorbing pass")

    tree:dispose()
  end)

-- #34: tick_next() must still reject calls outside an on_tick callback
-- (its guard moved from _is_ticking to _in_on_tick when the ticking
-- window widened).
  it("tick_next_outside_on_tick_still_errors", function()
    local T
    local TE = Epoch.extend("TE", {
      init = function()
        return function() end
      end,
    })
    local ProbeTicker = Ticker.extend("ProbeTicker", {
      bootstrap = function(_, s)
        s:on_tick(function(ctx)
          ctx:tick_next()
        end)
        return TE.new()
      end,
    })
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        T = s:call(ProbeTicker.new())
      end,
    })

    local tree = SpokeTree.spawn_manual(Root.new())
    assert.has_error(function()
      T:tick_next()
    end)
    tree:dispose()
  end)

  it("loop_guard_faults_self_retriggering_epoch_under_single_step_ticker", function()
    local ticks = 0
    local tree = SpokeTree.spawn_manual(
      StepTicker.new(SelfRetrigger.new(5000, function() ticks = ticks + 1 end)),
      { logger = quiet_logger })

    tree:flush()

    assert_loop_guard_fault(tree)
    assert.is_true(ticks < 5000)
    tree:dispose()
  end)

  it("loop_guard_faults_self_retriggering_epoch_under_drain_ticker", function()
    local ticks = 0
    local tree = SpokeTree.spawn_manual(
      DrainTicker.new(SelfRetrigger.new(5000, function() ticks = ticks + 1 end)),
      { logger = quiet_logger })

    tree:flush()

    assert_loop_guard_fault(tree)
    assert.is_true(ticks < 5000)
    tree:dispose()
  end)

  it("loop_guard_faults_ping_ponging_epochs_under_drain_ticker", function()
    local first_ports
    local second_ports
    local ticks = 0
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        s:call(Epoch.extend("First", {
          init = function(_, child_s)
            first_ports = child_s:ports()
            return function()
              ticks = ticks + 1
              if ticks < 5000 then
                second_ports:request_tick()
              end
            end
          end,
        }).new())
        s:call(Epoch.extend("Second", {
          init = function(_, child_s)
            second_ports = child_s:ports()
            return function()
              ticks = ticks + 1
              if ticks < 5000 then
                first_ports:request_tick()
              end
            end
          end,
        }).new())
      end,
    })
    local tree = SpokeTree.spawn_manual(DrainTicker.new(Root.new()), { logger = quiet_logger })

    tree:flush()

    assert_loop_guard_fault(tree)
    assert.is_true(ticks < 5000)
    tree:dispose()
  end)

  it("loop_guard_allows_single_step_ticker_to_work_through_many_epochs", function()
    local ticked = 0
    local Leaf = Epoch.extend("Leaf", {
      init = function()
        return function()
          ticked = ticked + 1
        end
      end,
    })
    local Group = Epoch.extend("Group", {
      init = function(_, s)
        for _ = 1, 250 do
          s:call(Leaf.new())
        end
      end,
    })
    local Root = Epoch.extend("Root", {
      init = function(_, s)
        for _ = 1, 6 do
          s:call(Group.new())
        end
      end,
    })
    local tree = SpokeTree.spawn_manual(StepTicker.new(Root.new()))

    tree:flush()

    assert.is_nil(tree.fault)
    assert.are.same(ticked, 1500)
    tree:dispose()
  end)

  it("loop_guard_limit_is_configurable_and_zero_disables_it", function()
    for _, max_passes in ipairs({ 5000, 0 }) do
      local ticks = 0
      local tree = SpokeTree.spawn_manual(
        DrainTicker.new(SelfRetrigger.new(3000, function() ticks = ticks + 1 end), max_passes),
        { logger = quiet_logger })

      tree:flush()

      assert.is_nil(tree.fault)
      assert.are.same(ticks, 3000)
      tree:dispose()
    end
  end)

  it("loop_guard_starts_over_when_ticker_runs_out_of_work", function()
    local reader
    local reader_ticks = 0
    local eager = SpokeTree.spawn_eager(Epoch.extend("Reader", {
      init = function(_, s)
        reader = s:ports()
        return function()
          reader_ticks = reader_ticks + 1
        end
      end,
    }).new())
    local writer = SpokeTree.spawn(Epoch.extend("Writer", {
      init = function()
        return function()
          for _ = 1, 3000 do
            reader:request_tick()
          end
        end
      end,
    }).new())

    assert.is_nil(eager.fault)
    assert.are.same(reader_ticks, 3001)
    eager:dispose()
    writer:dispose()
  end)

-- #40: port of TickerTests.Ticker_AlwaysTicksLowestPendingCoordFirst_UnderChaoticScheduling —
-- fixed-seed fuzz (LCG stands in for upstream's Random): under scrambled
-- request order, every TickNext must deliver the compare_to-min of the
-- pending set; runs both within packed depth and beyond it (re-arm phase).
  it("lowest_pending_coord_first_under_chaotic_scheduling", function()
    local function run_fuzz(max_level, rounds)
      local seed = 20240816
      local function rand(n)
        seed = (1103515245 * seed + 12345) % 2147483648
        return seed % n
      end

      local ports = {}
      local ticked = {}
      local all_ids = {}
      local rank = {}
      local next_rank = 0
      local function topology(level, id)
        local node = { id = id, children = {} }
        all_ids[#all_ids + 1] = id
        if level < max_level then
          if level < 4 then
            for i = 1, 2 do
              node.children[#node.children + 1] = topology(level + 1, id .. "." .. i)
            end
          else
            node.children[1] = topology(level + 1, id .. ".c")
          end
        end
        return node
      end
      local function assign_rank(node)
        for _, child in ipairs(node.children) do
          assign_rank(child)
        end
        next_rank = next_rank + 1
        rank[node.id] = next_rank
      end
      local root = topology(0, "r")
      assign_rank(root)

      local function build(node)
        local Node = Epoch.extend("Node", {
          -- Only requested nodes may tick: no auto-arm at attach.
          auto_arm_tick_after_init = false,
          constructor = function(self, id)
            self.id = id
          end,
          init = function(self, s)
            ports[self.id] = s:ports()
            for _, child in ipairs(node.children) do
              s:call(build(child))
            end
            return function()
              ticked[#ticked + 1] = self.id
            end
          end,
        })
        -- Pass the name explicitly so _new_instance doesn't consume the id.
        return Node.new("Node", node.id)
      end

      local ticker_ports
      local RootTicker = Ticker.extend("RootTicker", {
        bootstrap = function(_, s)
          ticker_ports = s:ports()
          s:on_tick(function(context)
            while ticker_ports:has_pending() do
              context:tick_next()
            end
          end)
          return build(root)
        end,
      })

      local tree = SpokeTree.spawn_manual(RootTicker.new())

      for _ = 1, rounds do
        -- Random subset, Fisher-Yates scrambled, always non-empty.
        local shuffled = {}
        for _, id in ipairs(all_ids) do
          if rand(100) < 70 then
            shuffled[#shuffled + 1] = id
          end
        end
        if #shuffled == 0 then
          shuffled[#shuffled + 1] = all_ids[1 + rand(#all_ids)]
        end
        for i = #shuffled, 2, -1 do
          local j = 1 + rand(i)
          shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
        end
        for _, id in ipairs(shuffled) do
          ports[id]:request_tick()
        end
        tree:flush()
        local expected = {}
        for _, id in ipairs(shuffled) do
          expected[#expected + 1] = id
        end
        table.sort(expected, function(left, right)
          return rank[left] < rank[right]
        end)
        assert.are.same(ticked, expected)
        ticked = {}
      end

      tree:dispose()
    end

    run_fuzz(10, 12)  -- within packed depth (16 layers)
    run_fuzz(23, 12)  -- beyond packed depth: coords fall back to cursors
  end)

  it("ports_and_tick_context_are_reused_per_ticker", function()
    local ports_a, ports_b
    local contexts = {}
    local child_ports
    local CustomTicker = Ticker.extend("CustomTicker", {
      bootstrap = function(_, s)
        ports_a = s:ports()
        ports_b = s:ports()
        s:on_tick(function(ctx)
          contexts[#contexts + 1] = ctx
          ctx:tick_next()
        end)
        return Epoch.extend("Child", {
          init = function(_, cs)
            child_ports = cs:ports()
            return function() end
          end,
        }).new()
      end,
    })

    local tree = SpokeTree.spawn_manual(CustomTicker.new())
    assert.are.equal(ports_a, ports_b)
    tree:flush()
    child_ports:request_tick()
    tree:flush()
    assert.are.same(#contexts, 2)
    assert.are.equal(contexts[1], contexts[2])
    tree:dispose()
  end)

end)
