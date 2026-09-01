-- Public facade for spoke-lua: require("src.spoke") returns an aggregate table
-- of the 13 public classes (#2 decision). SpokeRuntime and the utility types
-- (Heap, PackedTreeCoords, SpokeException, ...) stay internal; deep requires
-- are not blocked — tests and advanced usage can still reach the modules
-- directly under src/spoke/runtime/ and src/spoke/reactive/.

local Epoch = require("src.spoke.runtime.epoch")
local Ticker = require("src.spoke.runtime.ticker")
local SpokeTree = require("src.spoke.runtime.spoke_tree")
local Dock = require("src.spoke.runtime.dock")
local LambdaEpoch = require("src.spoke.runtime.lambda_epoch")
local SpokeHandle = require("src.spoke.runtime.spoke_handle")

local Trigger = require("src.spoke.reactive.trigger")
local State = require("src.spoke.reactive.state")
local Effect = require("src.spoke.reactive.effect")
local Reaction = require("src.spoke.reactive.reaction")
local Memo = require("src.spoke.reactive.memo")
local Phase = require("src.spoke.reactive.phase")
local EffectBuilder = require("src.spoke.reactive.effect_builder")

return {
  -- Runtime layer
  Epoch = Epoch,
  Ticker = Ticker,
  SpokeTree = SpokeTree,
  Dock = Dock,
  LambdaEpoch = LambdaEpoch,
  SpokeHandle = SpokeHandle,
  -- Reactive layer
  Trigger = Trigger,
  State = State,
  Effect = Effect,
  Reaction = Reaction,
  Memo = Memo,
  Phase = Phase,
  EffectBuilder = EffectBuilder,
}
