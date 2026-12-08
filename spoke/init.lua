local SpokeRuntime = require("spoke.runtime.spoke_runtime")
local Epoch = require("spoke.runtime.epoch")
local Ticker = require("spoke.runtime.ticker")
local SpokeTree = require("spoke.runtime.spoke_tree")
local Dock = require("spoke.runtime.dock")
local LambdaEpoch = require("spoke.runtime.lambda_epoch")
local SpokeHandle = require("spoke.runtime.spoke_handle")

local Trigger = require("spoke.reactive.trigger")
local State = require("spoke.reactive.state")
local Effect = require("spoke.reactive.effect")
local Reaction = require("spoke.reactive.reaction")
local Memo = require("spoke.reactive.memo")
local Phase = require("spoke.reactive.phase")
local EffectBuilder = require("spoke.reactive.effect_builder")

---@class Spoke.API
---@field Epoch Spoke.EpochClass
---@field Ticker Spoke.TickerClass
---@field SpokeTree Spoke.SpokeTreeClass
---@field Dock Spoke.DockClass
---@field LambdaEpoch Spoke.LambdaEpochClass
---@field SpokeHandle Spoke.SpokeHandleClass
---@field Trigger Spoke.TriggerClass
---@field State Spoke.StateClass
---@field Effect Spoke.EffectClass
---@field Reaction Spoke.ReactionClass
---@field Memo Spoke.MemoClass
---@field Phase Spoke.PhaseClass
---@field EffectBuilder Spoke.EffectBuilderClass
---@field batch fun(fn: fun(...: any), ...: any)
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
  ---@diagnostic disable-next-line: duplicate-set-field
  batch = SpokeRuntime.batch,
}
