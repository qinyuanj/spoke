local Epoch = require("common.packages.spoke.runtime.epoch")
local Ticker = require("common.packages.spoke.runtime.ticker")
local SpokeTree = require("common.packages.spoke.runtime.spoke_tree")
local Dock = require("common.packages.spoke.runtime.dock")
local LambdaEpoch = require("common.packages.spoke.runtime.lambda_epoch")
local SpokeHandle = require("common.packages.spoke.runtime.spoke_handle")

local Trigger = require("common.packages.spoke.reactive.trigger")
local State = require("common.packages.spoke.reactive.state")
local Effect = require("common.packages.spoke.reactive.effect")
local Reaction = require("common.packages.spoke.reactive.reaction")
local Memo = require("common.packages.spoke.reactive.memo")
local Phase = require("common.packages.spoke.reactive.phase")
local EffectBuilder = require("common.packages.spoke.reactive.effect_builder")

---@class Spoke.API
---@field Epoch Spoke.Epoch
---@field Ticker Spoke.Ticker
---@field SpokeTree Spoke.SpokeTree
---@field Dock Spoke.Dock
---@field LambdaEpoch Spoke.LambdaEpoch
---@field SpokeHandle Spoke.SpokeHandle
---@field Trigger Spoke.Trigger<any>
---@field State Spoke.State<any>
---@field Effect Spoke.Effect<any>
---@field Reaction Spoke.Reaction
---@field Memo Spoke.Memo<any>
---@field Phase Spoke.Phase
---@field EffectBuilder Spoke.EffectBuilder
return {
  Epoch = Epoch,
  Ticker = Ticker,
  SpokeTree = SpokeTree,
  Dock = Dock,
  LambdaEpoch = LambdaEpoch,
  SpokeHandle = SpokeHandle,
  Trigger = Trigger,
  State = State,
  Effect = Effect,
  Reaction = Reaction,
  Memo = Memo,
  Phase = Phase,
  EffectBuilder = EffectBuilder,
}
