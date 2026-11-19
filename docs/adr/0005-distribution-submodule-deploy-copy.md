# 发布与复用形态：git submodule + 部署时拷贝

> **Status: distribution mechanism superseded by [0013](0013-consumer-selected-distribution.md)** —
> submodule 不再是唯一引入方式；SHA、同源与整包字节镜像纪律以 0013 为准。
>
> **目标宿主已切换为 SE 世界编辑器**（[ADR 0011](0011-se-is-the-only-target-host.md)）；
> 正文中的原点版举例按历史记录读。

> **Status: package location superseded by [0009](0009-package-layout-common-packages.md)** —
> 落位前缀已改为 `common/packages/spoke/`；其余正文保留当时的决策记录。

蛋仔宿主沙盒移除了 `package` 库，`require` 只允许加载 `script` 目录下的模块
（monopoly/docs/reference/eggy/guide/env.md）——宿主侧根本没有 `package.path` 可改，
库的接入机制只能是**文件物理落位**到消费方项目的 script 目录树。monopoly 的现行部署
（tools/packages/ops/deploy.lua）是把 `src/` 按字节镜像拷进 `Desktop/dev/LuaSource_大富翁`。

spoke 内部所有 require 硬编码 `src.spoke.` 前缀（#2 决议，repo 根相对），因此库在
任何消费方都必须落在其 require 根的 `src/spoke/` 处——这是一个不可协商的落位约束。

## 决策

- **引入机制：git submodule**。消费方 repo 挂 spoke 为 submodule，部署脚本加一步把
  submodule 的 `src/spoke/` 拷进部署树的 `src/spoke/`。spoke 是活跃维护的独立库，
  monopoly ADR 0026"vendor 收编进 src/"的逻辑（拷一次就分叉的历史遗留代码）不适用。
- **落位固定为 `src/spoke/`**：消费方的 `src/` 与库的 `src/spoke/` 同树共存，不冲突。
  不为命名隔离改库前缀（那等于修订 #2，成本不值）。
- **版本纪律：submodule SHA 即版本**，不打 semver tag。当前只有一个消费方、一条 main
  分支，semver 没有实际消费者；出现跨项目升级协调成本时再升级。
- **接入文档写通用版**：一份"蛋仔宿主接入指南"（script 目录约束 + 落位 `src/spoke/`
  + deploy 拷贝片段），monopoly 只是第一个实例。

## Considered Options

- **vendored 源码拷贝（拷进消费方 src/spoke/ 并提交）** — 否决：丢版本溯源，更新靠
  重拷，与"忠实全量、持续迭代"的取向相反；适合拷一次就分叉的场景，spoke 不是。
- **改库前缀为 `spoke.` 以脱离消费方 src/ 树** — 否决：改动全库 + 测试 + spec +
  README 以修订 #2，换来的只是命名洁癖。
- **LuaRocks / rockspec 包形态** — 否决：宿主沙盒无 `package` 库，包管理器产物到不了
  运行时；本地工具链也不需要。

## Consequences

- spec.md §2.1 的"added to the Eggy host package.path"表述修正为物理落位约束
  （宿主沙盒移除 `package` 库，require 限 `script` 目录）。
- 消费方接入步骤（通用指南）：submodule → deploy 拷贝 `src/spoke/` →
  `require("src.spoke")`。
- monopoly 迁移本身仍属 Out of scope；指南只描述机制，不做迁移。

来源：wayfinder ticket [#16 决定库的发布与复用形态](http://lzxsvn:3000/qinyuanj/spoke/issues/16)。
