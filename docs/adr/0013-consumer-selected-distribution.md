# 分发方式由消费方选择：SHA、同源与整包字节镜像是契约

> **Status: superseded by [ADR 0014](0014-general-purpose-lua-54-library.md)** —
> 本仓已移除 `spoke_eggy` 与 SE 专属分发约定并转为通用 Lua 5.4 库；正文保留历史记录。
>
> 取代 [ADR 0005](0005-distribution-submodule-deploy-copy.md) 的 submodule-only 引入机制；
> 物理落位、包布局与宿主包边界仍分别由 ADR 0009、0012 规定。

ADR 0005 否决 vendored 纯拷贝，是因为当时认定它会丢失版本溯源。se-fish 的实际接入证明，
消费方可以用完整上游 commit SHA 记账，并把核心包、宿主包和技能保持在同一版本；
因此获取源码的机械方式不必再由上游限定。

## 决策

1. **消费方自选 submodule 或纯拷贝。** submodule 指针或消费方版本台账都必须固定完整上游
   commit SHA；纯拷贝不等于可以失去来源，也不引入 semver 或独立的包内版本号。
2. **一次同步只对应一个上游 SHA。** `common/packages/spoke/`、使用时的
   `common/packages/spoke_eggy/` 与 `.agents/skills/spoke/` 必须同源。消费方可把技能副本
   放在自己的 agent skills 目录，但文件内容保持逐字一致，技能不进宿主部署树。
3. **整包字节镜像，不做选择性拷贝或本地补丁。** 镜像要删除目标中已失效的旧文件，保留 LF
   与无 BOM；包或技能需要变化时回上游修改，再整体同步。等待上游修复期间，消费方可在
   技能副本之外保留临时覆盖条款，同步修复版时删除。
4. **落位与运行边界不变。** 核心包仍物理落在 `common/packages/spoke/`，宿主包平级且可选；
   消费方自行承担所选分发方式的克隆、部署与同步成本。

## Considered Options

- **只允许 submodule** — 不再采用：它能自动记录 SHA，但并非唯一能做到这一点的方式；
  强制使用还会把递归克隆和 submodule 根 `.git` 指针的部署风险强加给纯拷贝消费方。
- **允许消费方就地改写包或技能** — 否决：这会产生无法逐字同步的分叉，并使同 SHA 失去意义。

## Consequences

- 接入指南分别说明 submodule 与纯拷贝，共同验收同 SHA、整包镜像和副本零修改。
- ADR 0005 保留历史正文；其中关于 vendored 拷贝必然丢失溯源的判断由本决定的新证据修正。
- 消费方同步后应做字节差异核对；只比较文件存在性或做增量合并不满足本契约。

来源：se-fish 维护者关于技能分发与宿主 API 口径的问卷。
