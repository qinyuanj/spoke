# 库形态：整包落位 `common/packages/spoke/`，门面 `api.lua`

> **Status: superseded by [ADR 0014](0014-general-purpose-lua-54-library.md)** —
> 本仓已转为通用 Lua 5.4 库，落位改为 `spoke/`、门面改为 `spoke/init.lua`；正文保留历史记录。
>
> **目标宿主已切换为 SE 世界编辑器**（[ADR 0011](0011-se-is-the-only-target-host.md)）。
> 本文的落位/分发机制与宿主能力无关，继续有效；正文中的原点版举例按历史记录读。
> 「一个包」指核心包本身仍是一个包；SE 宿主层是它平级的第二个包，方向见
> [ADR 0012](0012-host-package-outside-the-core.md)。

spoke 以库的形式分发，ADR 0005 的接入机制（git submodule + 部署时字节拷贝、SHA 即版本）
继续有效。但 ADR 0005 把落位钉在消费方 `src/spoke/`，并把"改库前缀以脱离消费方 src/ 树"
列为否决项。本文推翻那两条，改采蛋仔 SE（se-fish）的 `common/packages/<包>/` 布局。

依据的事实（取自 se-fish 仓库）：

- **模块名 = 仓库根起算的点号路径**，第一段是端目录名，不是项目名：
  `common/packages/ability_system/registry.lua` → `require("common.packages.ability_system.constants")`。
- **包没有 manifest**：无 `init.lua`、无 `package.json`、无 `*.rockspec`；包名就是目录名。
  对外门面是 `api.lua`，业务直接 require 它，不在上一层复制导出名单
  （`docs/packages-reference.md:12`）。
- **包按原始字节整包覆盖，仓库是唯一真源**，包内无版本号、无来源 URL
  （`docs/packages-reference.md:10-11`）。这与 spoke 的"submodule SHA 即版本 + 部署字节镜像"
  是同一套生命周期，所以落进 `packages/` 不是语义借用，而是沿用平台既有的处置方式。
- **全仓 653 个 Lua 文件里没有任何一次 require 指向目录**（两处疑似是断言字符串）。
  宿主侧是否支持 `?/init.lua` 折叠，仓库内没有任何证据。

## 决策

- **落位 `common/packages/spoke/`**；库内所有 require 的前缀是 `common.packages.spoke.`。
  仓库根即模块根，同一个模块名在测试里和在消费方里逐字相同——不需要任何路径映射表。
- **门面是 `api.lua`，不是 `init.lua`**。消费方写 `require("common.packages.spoke.api")`。
  不把"宿主支持目录折叠"这种未验证的行为写进分发契约。
- **一个包，包内两层**：`runtime/` 与 `reactive/` 作为子目录保留；
  拆成两个包会制造跨包依赖与版本错配。深 require 不封。
- **`tests/` 留在仓库根**，镜像包内路径；测试不进包，部署不拷。
- **一条自守卫**：包内模块只许 require `common.packages.spoke.` 前缀，且包内不得出现
  `init.lua`（`tests/package_boundary_spec.lua`）。
- **`packages/` 的语义**：指"按整包覆盖处置的交付单元"，同时容纳官方包与自研库；
  不再用"官方包专属"来读这个目录。

## Considered Options

- **保留 `src/spoke/`（ADR 0005 原决议）** — 否决：消费方的项目布局已经是
  `common/packages/`，库赖在 `src/` 等于让每次接入都维护第二套落位规则。
- **门面保留 `init.lua`** — 否决：靠目录折叠加载，而全生态无一先例、宿主侧无任何证据。
- **拆成 `spoke_runtime` / `spoke_reactive` 两个包** — 否决：reactive 依赖 runtime 的
  Heap 与 TreeCoords，拆包只会制造跨包依赖。
- **全盘照搬 se-fish 骨架**（client/server/common 三层、`eggy.json`、`policy.edn`、`tools/`）
  — 否决：spoke 是库不是宿主工程；se-fish 自己也把工具留在平铺结构里，明确拒绝迁进
  packages/foundation 结构（`tools/cli.lua:2`）。
- **留 `src/spoke/` 转发 shim 过渡** — 否决：当前只有一个消费方且尚未接线，两套前缀长期
  并存的代价高于一次性改写。

## Consequences

- 全库 require、21 个 spec、README、`docs/spec.md`、接入指南一次性改写，无 shim。
- ADR 0005 由本文取代；其 submodule + 部署拷贝机制与版本纪律继续有效。ADR 0007 / 0008 中
  出现的 `src/spoke/` 是当时路径的历史记录，以本文为准。
- 接入步骤的拷贝源与目标都变成 `common/packages/spoke/`（`docs/eggy-host-integration-guide.md`）。
- 宿主是否支持目录折叠仍是未验证事实；本决策不依赖它，将来若被证伪也无需回退。

来源：用户请求——把仓库的 `src/` 布局改成蛋仔 SE 的 `common/packages` 布局，参考 se-fish 项目。
