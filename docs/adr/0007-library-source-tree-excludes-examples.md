# 库分发：源码仓不附带 examples

spoke-lua 以库的形式通过 git submodule 和部署时物理拷贝接入蛋仔宿主（ADR 0005）。消费方
只需要 `src/spoke/`，但仓库此前还在 `examples/` 携带 BaseDefence 游戏、宿主 mock 和
集成示例，并连同 `tests/examples/` 一起进入测试与覆盖率配置。这会让库的源码树包含大量
与本库公共面无关的玩法、EUI 和宿主适配代码。

## 决策

- **源码仓不包含 `examples/` 或 `tests/examples/`。**
- 消费方项目可以保留自己的示例代码，或从历史分支恢复实现；本仓库不再交付可运行玩法。
- 集成范式文档保留在 `docs/integration-best-practices.md`，ADR 0004 的 Auto-first 姿势
  继续作为用户侧指导。
- 本地测试、覆盖率和 CRAP 配置只面向 `src/`、`acceptance/` 以及核心测试/工具链。

## Considered Options

- **保留 examples 并继续随库分发** — 会让库消费者接收 12,885 行与核心运行时无关的
  BaseDefence、宿主 mock 和 EUI 代码；与 ADR 0005 的物理落位分发目标冲突。已否决。
- **将 example 代码迁移到文档片段** — 会失去运行示例的测试价值，且将大块实现散进文档；
  文档只保留姿势，历史分支保留可运行实现。已否决。
- **建立独立 examples 仓库** — 将来若示例重新成为独立交付物可以采用；当前没有足够
  消费方或发布需求证明额外仓库成本。已推迟。

## Consequences

- 本仓库的默认测试仅运行核心库、接受步骤和工具链测试，不再执行 BaseDefence 的 240 个
  游戏级测试。
- `lua tools/cli.lua tests` 目前运行 313 个测试；全量接受测试在 `features/` 下验证
  `examples/` 与 `tests/examples/` 不存在，并验证 `src.spoke` 门面仍可加载。
- ADR 0004 中“示例毕业进 main”的交付后果和 ADR 0006 中 `s:coroutine` 位于
  `examples/base_defence/` 的实现位置被本文取代；这两条 ADR 关于消费方用法和架构姿势仍有效。
- 若未来再次需要仓库内示例，应当重新评估独立示例仓库或子模块，而不是简单把本次删除的
  12,885 行恢复到库分发树中。

来源：operator task `项目瘦身`。
