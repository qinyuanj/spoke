local Epoch = require("src.spoke.runtime.epoch")
local PackedTreeCoords = require("src.spoke.runtime.packed_tree_coords")
local SpokeRuntime = require("src.spoke.runtime.spoke_runtime")

-- Dock: an Epoch with a dynamic keyed child collection. Children can be attached
-- and detached at any time, outside the Init/Tick builder windows.
--
-- NOTE: In upstream C#, Dock keys are any object (the docs use game-entity
-- instances, e.g. dock.Effect(unit, Aura(unit))). spoke-lua deliberately
-- restricts keys to non-empty strings to match Export/Import key semantics
-- (spec §3.8). When porting C# code that uses entity instances as keys,
-- assign each entity a stable string id (e.g. tostring(entity.id)) and use
-- that instead.
local Dock = Epoch.extend("Dock", {
  constructor = function(self)
    self._child_slots = {}
    self._slot_by_key = {}
    self._live_count = 0
    self._is_detaching = false
  end,

  init = function(self, s)
    s:on_cleanup(function()
      self._is_detaching = true
      for index = #self._child_slots, 1, -1 do
        local slot = self._child_slots[index]
        if slot and slot.epoch then
          slot.epoch:detach()
        end
      end
      self._child_slots = {}
      self._slot_by_key = {}
      self._live_count = 0
    end)
    return nil
  end,

  call = function(self, key, epoch)
    if self._is_detaching then
      error("Cannot Call while detaching", 2)
    end
    if type(key) ~= "string" or key == "" then
      error("Dock keys must be non-empty strings", 2)
    end
    if type(epoch) ~= "table" or type(epoch._attach) ~= "function" then
      error("Dock:call expects an Epoch", 2)
    end
    if epoch._attached then
      error("Dock:call expects an unattached Epoch", 2)
    end

    SpokeRuntime.push({ type = "Dock", epoch = self, phase = "Dock" })
    local ok, result = xpcall(function()
      self:drop(key)

      if #self._child_slots > PackedTreeCoords.MAX_INDEX
          and self._live_count * 2 <= #self._child_slots then
        self:_compact(false)
      end

      local index = #self._child_slots
      self._slot_by_key[key] = index
      self._child_slots[index + 1] = { key = key, epoch = epoch }
      self._live_count = self._live_count + 1

      local child_ticker = self._is_ticker and self or self._ticker
      epoch:_attach(self, index, child_ticker, nil, self._tree)
      return epoch
    end, function(error_value)
      return error_value
    end)
    SpokeRuntime.pop()

    if not ok then
      error(result, 0)
    end
    return result
  end,

  -- Port of upstream DockExtensions.Dock.Effect: attach a keyed Effect whose
  -- lifetime follows the Dock slot; calling under an existing key detaches the
  -- previous effect first (via call -> drop). Argument shapes match
  -- EffectBuilder:effect: (key, block [, triggers]) or
  -- (key, name, block [, triggers]), with triggers as varargs or one array.
  -- The reactive modules are required lazily to avoid a require cycle
  -- (effect_builder requires dock).
  effect = function(self, a, b, ...)
    if type(a) ~= "string" or a == "" then
      error("Dock keys must be non-empty strings", 2)
    end
    local Effect = require("src.spoke.reactive.effect")
    local parse_effect_args = require("src.spoke.reactive.computation")._parse_effect_args
    local name, block, triggers = parse_effect_args(b, ...)
    if name ~= nil then
      return self:call(a, Effect.new(name, block, triggers))
    end
    return self:call(a, Effect.new(block, triggers))
  end,

  drop = function(self, key)
    if key == nil then
      return
    end
    if type(key) ~= "string" then
      error("Dock keys must be non-empty strings", 2)
    end
    local slot = self._slot_by_key[key]
    if slot == nil then
      return
    end
    local index = slot  -- 0-based coordinate index
    local child = self._child_slots[index + 1].epoch

    local handle = child._frame_handle
    if handle and handle:is_alive() then
      handle:on_pop_self(function()
        child:detach()
      end)
    else
      child:detach()
    end

    self._child_slots[index + 1] = { key = key, epoch = nil }
    self._slot_by_key[key] = nil
    self._live_count = self._live_count - 1
    if self._live_count == 0 then
      self._child_slots = {}
      self._slot_by_key = {}
    end
  end,

  _compact = function(self, reindex_all)
    local write_index = 0
    for read_pos = 1, #self._child_slots do
      local slot = self._child_slots[read_pos]
      if slot and slot.epoch then
        if reindex_all or write_index ~= (read_pos - 1) then
          self._child_slots[write_index + 1] = slot
          self._slot_by_key[slot.key] = write_index
          slot.epoch:_reindex(write_index)
        end
        write_index = write_index + 1
      end
    end
    for i = #self._child_slots, write_index + 1, -1 do
      self._child_slots[i] = nil
    end
  end,

  _refresh_coords = function(self)
    Epoch._refresh_coords(self)
    -- Dock children live outside the attachment list; compact and renumber
    -- them like upstream Compact(reindexAll: true) so coords stay packable
    -- even when nested docks have holes (each _reindex refreshes the child
    -- subtree's coords).
    self:_compact(true)
  end,

  _get_children = function(self, store)
    store = store or {}
    for _, slot in ipairs(self._child_slots) do
      if slot and slot.epoch then
        store[#store + 1] = slot.epoch
      end
    end
    return store
  end,
})

return Dock
