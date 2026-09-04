-- base_defence 测试的共享夹具。目标：把散落在 19 个 *_test.lua 里的 reset 样板与
-- advance 变体收敛成一个 interface 小、实现集中的深 module。
--
--   reset_host()                场景 + 基础层时间/事件队列的完整归零
--   advance(ctx, seconds, step) tick + flush ctx 拥有的手动树
--
-- 说明：
--   - 模块持 saga 级单例 host / base_host（require 返回同一张表），各测试文件里的
--     `local host = require(...)` 指向同一个对象，原地重置即可。
--   - 本文件是 `_test.lua` 之外的普通模块，run.lua 的发现脚本只收集 `*_test.lua`，
--     因此不会被当成测试类。

local M = {}

local base_host = require("examples.host_mock")
local host = require("examples.base_defence.host_mock")

-- 完整归零。base_defence 的 host.reset_scene() 只清 EUI/实体/输入帧态；这里补齐
-- 输入持久态（_keys_held / _mouse_position / _pointer_over_ui）与基础层时钟 + 事件队列。
-- 注意不要直接给 host.time 赋值：它经 __index 代理到底层 base_host，直接赋值会在
-- host 表上留下 shadow 值；base_host.reset() 在底层正确定位，跳过这个陷阱。
function M.reset_host()
  host.reset_scene()
  host.input._keys_held = {}
  host.input._mouse_position = { x = 0, y = 0 }
  host.input._pointer_over_ui = false
  base_host.reset()
end

-- 推进 ctx.game_tick 前进 seconds（按 step 拆帧），再 flush ctx 拥有的手动树。
-- ctx.tree 为单树，ctx.trees 为多树，都可缺省。Auto 树不进这两个字段——它们随
-- SpokeRuntime 自重排，flush 反而有害；所以这里 flush 到的只会是手动树。
function M.advance(ctx, seconds, step)
  ctx.game_tick:advance(seconds, step)
  if ctx.trees then
    for _, tree in ipairs(ctx.trees) do
      tree:flush()
    end
  end
  if ctx.tree then
    ctx.tree:flush()
  end
end

-- GameRoot 组合根的四张配置子表，收进一个 interface 小的工厂。
-- 基础默认值取完整战役（campaign）场景；测试按需用覆盖表改字段。
-- host / game_tick 不入这里：它们由调用方各自的 make_context 提供。
function M.game_config(opts)
  opts = opts or {}
  return {
    game_state = {
      core_max_hp = opts.core_max_hp or 100,
      start_money = opts.start_money or 100,
      dimensions = opts.dimensions or { x = 40, z = 40 },
      core_position = opts.core_position, -- 缺省为 nil，GameRoot 端回退到原点
    },
    wave_director = {
      lull_duration = opts.lull_duration or 2,
      front_reveal_time = opts.front_reveal_time or 0.5,
      spawn_interval = opts.spawn_interval or 0.2,
      enemy_count = opts.enemy_count or 1,
      spawn_margin = opts.spawn_margin or 2,
      pick_front = opts.pick_front or function() return "South" end,
      waves = opts.waves,
    },
    enemy = {
      max_hp = opts.enemy_max_hp or 10,
      move_speed = opts.enemy_move_speed or 0,
      stop_distance = opts.enemy_stop_distance or 1.2,
      fire_rate = opts.enemy_fire_rate or 2,
      damage = opts.enemy_damage or 10,
    },
    resources = opts.resources or {
      {
        position = { x = 2.5, y = 0, z = 0 },
        start_resources = 1000,
        collect_time = 1,
      },
    },
  }
end

return M