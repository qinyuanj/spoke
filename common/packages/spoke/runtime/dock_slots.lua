local PackedTreeCoords = require("common.packages.spoke.runtime.packed_tree_coords")

---@class Spoke.DockSlot
---@field key string
---@field epoch Spoke.Epoch?

---@class Spoke.DockSlots
local DockSlots = {}

---@param dock Spoke.Dock
function DockSlots.reset(dock)
  dock._child_slots = {}
  dock._slot_by_key = {}
  dock._live_count = 0
end

---@param dock Spoke.Dock
---@return boolean
function DockSlots.should_compact(dock)
  return #dock._child_slots > PackedTreeCoords.MAX_INDEX
    and dock._live_count * 2 <= #dock._child_slots
end

---@param dock Spoke.Dock
---@param key string
---@param epoch Spoke.Epoch
---@return integer
function DockSlots.append(dock, key, epoch)
  local index = #dock._child_slots
  dock._slot_by_key[key] = index
  dock._child_slots[index + 1] = { key = key, epoch = epoch }
  dock._live_count = dock._live_count + 1
  return index
end

---@param dock Spoke.Dock
---@param key string
---@return Spoke.Epoch?
function DockSlots.find(dock, key)
  local index = dock._slot_by_key[key]
  if index == nil then
    return nil
  end
  ---@diagnostic disable-next-line: need-check-nil
  return dock._child_slots[index + 1].epoch
end

---@param dock Spoke.Dock
---@param key string
function DockSlots.release(dock, key)
  local index = dock._slot_by_key[key]
  if index == nil then
    return
  end
  dock._child_slots[index + 1] = { key = key, epoch = nil }
  dock._slot_by_key[key] = nil
  dock._live_count = dock._live_count - 1
  if dock._live_count == 0 then
    dock._child_slots = {}
    dock._slot_by_key = {}
  end
end

---@param slot? Spoke.DockSlot
---@return boolean
local function is_live_slot(slot)
  return slot ~= nil and slot.epoch ~= nil
end

---@param dock Spoke.Dock
---@param slot Spoke.DockSlot
---@param write_index integer
local function move_slot(dock, slot, write_index)
  dock._child_slots[write_index + 1] = slot
  dock._slot_by_key[slot.key] = write_index
  ---@diagnostic disable-next-line: need-check-nil
  slot.epoch:_reindex(write_index)
end

---@param dock Spoke.Dock
---@param size integer
local function truncate(dock, size)
  for index = #dock._child_slots, size + 1, -1 do
    dock._child_slots[index] = nil
  end
end

---@param dock Spoke.Dock
---@param reindex_all boolean
function DockSlots.compact(dock, reindex_all)
  local write_index = 0
  for read_pos = 1, #dock._child_slots do
    local slot = dock._child_slots[read_pos]
    if is_live_slot(slot) then
      if reindex_all or write_index ~= (read_pos - 1) then
        move_slot(dock, slot, write_index)
      end
      write_index = write_index + 1
    end
  end
  truncate(dock, write_index)
end

---@param dock Spoke.Dock
---@param store? Spoke.Epoch[]
---@return Spoke.Epoch[]
function DockSlots.children(dock, store)
  store = store or {}
  for _, slot in ipairs(dock._child_slots) do
    if is_live_slot(slot) then
      store[#store + 1] = slot.epoch
    end
  end
  return store
end

---@param dock Spoke.Dock
function DockSlots.detach_all(dock)
  for index = #dock._child_slots, 1, -1 do
    local slot = dock._child_slots[index]
    if is_live_slot(slot) then
      ---@diagnostic disable-next-line: need-check-nil
      slot.epoch:detach()
    end
  end
  DockSlots.reset(dock)
end

return DockSlots
