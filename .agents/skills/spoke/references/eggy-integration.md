# 蛋仔宿主集成参考

详细依据：`docs/integration-best-practices.md`、`docs/eggy-host-integration-guide.md`，范式决策见 ADR 0002、0004、0005、0009。集成代码属于消费方，核心库保持宿主无关。本仓只分发库：业务面板、宿主适配和演示代码不要塞进 `common/packages/` 冒充库的一部分，也不要恢复 `examples/`（ADR 0007）；在本仓里给集成姿势举例时，把片段留在文档里，或放在包树之外并标明非分发。

## 部署与加载

消费方 require 根下必须物理存在 `common/packages/spoke/`。宿主没有可配置的 `package.path`，目录折叠加载也没有作为契约验证，因此统一使用：

```lua
local spoke = require("common.packages.spoke.api")
```

通过 submodule 固定源码 SHA，部署时把包的原始字节镜像到相同路径。镜像要清除已删除的旧文件，不能只做增量合并。文档和脚本使用 PowerShell 7 / Windows 原生形式，保留 LF、无 BOM。

## 默认 Auto-first

每个 EUI 面板、玩法实体或 manager 拥有一棵小的 Auto 树。宿主事件回调修改 State 或 Trigger 后，SpokeRuntime 在回调返回前同步完成相关渲染。不要为核心添加 `SetTimeOut`、`EVENT.REPEAT_TIMEOUT` 或宿主全局读取。

Manual 只保留给高频写入合并、大计算逐步推进和单步调试。Manual spawn 只同步跑 root Init，通常立即补一次 `tree:flush()` 完成 Effect 挂载，再由消费方帧节拍驱动。

## 组合模式

- 树根常用一个首次挂载后不读信号的 Effect 来搭建子结构，因为 `effect/memo/phase/dock` 组合方法在 EffectBuilder 上，而不在普通 Epoch builder 上。
- join/leave 等结构事件不改变 State 值，使用静态 Trigger，例如 `s:effect(block, { roster_changed })`；score 等值变化通过 `s:d(state)` 跟踪。
- 在有效挂载窗口内捕获 `local dock = s:dock(...)` 到 upvalue，宿主事件之后调用 `dock:call(id, epoch)` / `dock:drop(id)`。
- 同一事件写多个 State 时，用 deep require 的 `SpokeRuntime.batch(fn)` 延迟 Auto 树 flush，让 Effect 只看到最外层 release 后的最终组合；普通 State subscriber 仍逐次收到每次写入。
- 退出、换场景、面板销毁时显式 `tree:dispose()`；宿主不会自动拆树。

## 错误处理

核心已经把用户块 fault 包装、树级停止和 Runtime 最终日志边界串起来。宿主侧通常不再用 pcall 包住每次 flush 或事件回调；检查 `tree.fault`，需要接管日志时替换 `SpokeError.log` 或提供 logger service。

## 集成评审清单

1. 是否默认使用多棵小 Auto 树，而 Manual 有明确理由？
2. 结构变化和值变化是否分别走静态 Trigger 与动态 signal？
3. 是否只捕获 ports / Dock，而没有在窗口后调用密封 builder？
4. 多状态写入是否 batch，树退出是否 dispose？
5. 核心包是否仍无宿主依赖，部署路径与 require 前缀是否逐字一致？
