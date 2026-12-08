# 分层：宿主包 `spoke_eggy` 在核心包之外，依赖单向

> **Status: superseded by [ADR 0014](0014-general-purpose-lua-54-library.md)** —
> `spoke_eggy` 已删除，本仓不再携带宿主包；正文保留历史记录。
>
> 承接 [ADR 0011](0011-se-is-the-only-target-host.md) 的单宿主裁决与 [ADR 0009](0009-package-layout-common-packages.md) 的整包落位：核心包内不写宿主抽象层，宿主层仍是 `common/packages/<包>/` 下的另一个包。

ADR 0011 定了「核心包内不出现宿主判断」，把「那宿主装配放哪」留给边界裁决。边界（issue #22）
与形状（issue #25）定稿、关局探针（issue #28）回来后，实现（issue #29）需要一个能长期站住的落位。

## 决策

1. **两个包，平级，不嵌套。** `common/packages/spoke/` 是核心：`api.lua` 的 13 类公共面，
   零宿主依赖。`common/packages/spoke_eggy/` 是 SE 宿主层，门面同样是 `api.lua`。
2. **依赖单向。** `spoke_eggy` 只 require `common.packages.spoke.` 前缀（门面 + 一处深 require
   `spoke_error`）；核心**不得** require `spoke_eggy`，也不得在代码里提及它。
   `tests/package_boundary_spec.lua` 双向断言这条纪律，两个方向都做过红灯证明。
3. **宿主包只买三样**：树的生命周期（`Unit.Destroying` → 翻 `is_alive` → detach）、带前缀的
   logger（默认实现转发回 `SpokeError.log`，这是包内唯一的深 require）、一个
   `State<boolean> is_alive`。**不买**帧节拍、不买时间源、不买关局总线。
4. **宿主包不进公共面。** `spoke_eggy` 不是 `api.lua` 的 13 类之一，核心行为零改动；
   消费方 require 的是 `common.packages.spoke_eggy.api`。
5. **部署多一条镜像规则。** 消费方在 `common/packages/spoke/` 之外再镜像
   `common/packages/spoke_eggy/`；ADR 0005 的 submodule + 字节拷贝机制不变，清单多一行。

## 为什么只能是这三样

| 职责 | 归属 | 依据 |
| --- | --- | --- |
| 树随宿主对象销毁而 dispose | 宿主包 | 上游 `SpokeBehaviour.OnDestroy → root.Dispose()` |
| `SpokeError.log` 带树名前缀 | 宿主包 | 核心已接受 `services.logger`（`spoke_tree.lua` 的 `bootstrap`），不需要新类型 |
| 生命周期信号化 | 宿主包，且只剩一个 | SE 只有 `Unit.Destroying`（无参）；没有 enable / start 事件，所以 `IsEnabled` / `IsStarted` 不造——永远为真的信号是谎话 |
| `Heartbeat:Connect` 帧节拍 | **消费方** | 上游宿主层全文无 `Update()`；泵留在游戏侧（`docs/integration-best-practices.md`） |
| 关局 / 换场景 teardown 总线 | **不做** | 关局那一刻引擎不调用任何 author 回调，总线没有触发源（issue #28） |
| 时间源 `World:GetServerTime()` | 不用 | `_clock` 是自增序号、只做排序键，不是时钟 |
| 核心内的宿主判断（`spoke.env`、启动门禁） | 不做 | ADR 0011 第 3 条 |

## Considered Options

- **宿主层放核心包内 `common/packages/spoke/host/`** — 否决：部署是整目录字节镜像（ADR 0005），
  进包就进每个消费方的 script 目录；本地两条 lane 都没有 `game`，包内宿主装配只能对桩测；
  核心包的「零宿主依赖」也会当场作废。ADR 0009 已用同样理由否过一次扩大包内公共面。
- **把 `is_alive` / 生命周期做进核心** — 否决：核心的唯一生命周期是 Epoch 的 Init / Tick / Detach，
  宿主对象的概念（Unit、Destroying）不属于它；ADR 0011 第 3 条已经禁止核心出现宿主判断。
- **包级关局 teardown 总线** — 否决：总线的火力全来自「有人手动调用」，而关局那一刻引擎不发任何
  author 回调（issue #28 实测零触发，连 `World` 根节点都不响），所以没有触发源；唯一剩下的调用方
  本来就握着自己要 dispose 的 handle。
- **宿主包也管帧节拍** — 否决：上游 `Spoke.Unity` 全文无 `Update()`，泵历来归游戏侧；把泵收进库会让
  每个消费方都被塞一个它可能不想要的 `Heartbeat` 连接。
- **把 logger 塞进 `api.lua` 的 13 类公共面** — 否决：为了一个前缀扩大核心公共面，ADR 0002 已用
  同样的理由否过同类扩展；默认 logger 转发回 `SpokeError.log` 保住了这个接管点。

## Consequences

- **`is_alive` 的边界**：只覆盖显式销毁（含级连），**不覆盖关局**。关局不触发 `Destroying`，所以
  「翻 false → Auto 刷一次 → dispose」这条链在关局时走不到；没 dispose 的树不会经过本包的清理链。
  关局后的 VM 寿命与树回收仍未取证（见 map #17 的 Not yet specified），本包不承诺额外的关局清理。
- **回调里不要读 Unit 的树**：真实 `Destroying` 回调中 `Parent` 已是 nil，`Name` 仍可读，所以 handle
  必须在连接时刻把需要的东西闭包住——`spoke_eggy` 就是这么写的。
- **客户端 Unit 的 `Name` 可能是空串**：不要拿它做唯一标识；`options.name` 为空时退回
  `"SpokeBehaviour"`。
- **两条 lane 的分工不变**：默认 lane 用假 Unit 驱动宿主包（它不读任何宿主全局）；沙盒 lane 仍只覆盖
  核心包的冷加载。宿主包的正确性靠默认 lane + 边界断言守着。
- **消费方多一个可选依赖**：不用宿主包就只镜像核心包，`spoke_eggy` 完全不参与。

来源：issue #29（实现）承接 #22（边界）与 #25（形状），`is_alive` 的边界由 #28 的真机探针改写。
