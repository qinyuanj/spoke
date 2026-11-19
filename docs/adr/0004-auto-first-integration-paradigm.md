# Auto-first：蛋仔宿主的集成范式

> **目标宿主已切换为 SE 世界编辑器**（[ADR 0011](0011-se-is-the-only-target-host.md)）。
> 本文写于切换前：文中"宿主无每帧回调"的前提在 SE 下不成立（SE 有 `RunService.Heartbeat`），
> **Auto-first 的结论不变**；`EVENT.REPEAT_TIMEOUT` 等原点版举例按历史记录读。

> 本文的 Auto-first 集成范式仍有效；其“示例在仓库 `examples/` 中交付”的后果已由
> [ADR 0007](0007-library-source-tree-excludes-examples.md) 取代。

上游 C# 实战（`Spoke.Unity` + 全部示例游戏，含完整的 05_BaseDefence）100% 用 Auto 树：
每个 `SpokeBehaviour` 在 `Awake` 里 spawn 自己的 Auto 树，之后任何事件回调里改了状态，
SpokeRuntime 就在当前调用栈上同步排空——**没有帧驱动器，没有帧的概念**。Manual 树在
上游全仓库零实战调用，文档自述是作者为过程生成 DSL 做的（把重计算拆到多帧）。

#11 曾把"宿主接入"推论为 Manual + `EVENT.REPEAT_TIMEOUT` 帧节拍（源于 #4 调研"宿主无每帧
回调"），#15 的原型两个示例也按此写。细读上游集成层后确认：蛋仔宿主单线程、事件驱动、
回调不抢占在途 Lua 调用——正是上游同步排空模型天然适配的环境。**帧节拍不是宿主约束的
推论，而是一种性能优化手段**，默认姿势不该为它让路。

## 决策

- **默认范式 Auto-first**：宿主事件回调里改状态 → 同步排空 → 渲染在回调返回前完成。
- **Manual 帧节拍保留给三个场景**：高频写入合并（拖拽/进度动画）、大计算分帧
  （`tree:tick()` 逐步推进）、调试单步。
- **树所有权：多棵小树**。每个 EUI 面板 / 玩法实体 / manager 一棵 Auto 树；共享状态走
  单例树 + export/import（上游 README："it's normal to have lots of small reactive trees"）。
- **Dock 捕获姿势：upvalue 闭包**。在挂载窗口内把 `s:dock()` 存进模块级/闭包 upvalue，
  宿主事件在窗口外 `call`/`drop`（上游对应物：EffectBlock 局部变量 + 实体引用 key）。
- **帧驱动器不进核心库**：核心保持零宿主依赖（#11）；需要的项目在消费方自行组合
  userland 片段（一个 `REPEAT_TIMEOUT` 驱动多棵 Manual 树），历史分支中的
  `examples/frame_pacing.lua` 不再随库分发（ADR 0007）。

## Considered Options

- **Manual-first（帧节拍为默认）** — 原型第一稿即此。否决：偏离上游默认姿势；把"每帧
  合并"的成本摊给所有场景，包括事件稀缺的场景；`SpokeRuntime.batch` 已覆盖"一次事件
  级联写多个状态"的合并需求（monopoly visual_hold 型攒批的对应物）。
- **双轨平级（不给默认）** — 否决：集成范式是新人第一问，没有默认等于把决策推给每个
  项目自己踩一遍坑。

## Consequences

- `examples/` 两个场景示例改写为 Auto 版毕业进 main；新增 `frame_pacing.lua` Manual
  recipe（含可复制帧驱动器片段）。原型初稿（Manual 版两场景）保留在
  `prototype/integration-examples` 分支（67b280f）作为 primary source。
- 最佳实践落 `docs/integration-best-practices.md`；spec §7 的宿主接入表述改为 Auto-first。
- 核心库不变：本次决策全部是 userland 组合姿势，不动 `src/`。

来源：wayfinder ticket [#15 编写蛋仔 EUI / 多人 role 场景的 spoke 集成示例与最佳实践](http://lzxsvn:3000/qinyuanj/spoke/issues/15)。
