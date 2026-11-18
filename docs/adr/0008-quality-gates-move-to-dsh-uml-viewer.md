# 质量门禁移出仓库：busted 单元测试，CRAP / 变异 / 重复结构交给 dsh-uml-viewer

> **Status: 其中"工具树"一节已被 [0010](0010-windows-native-environment.md) 取代** ——
> busted 改用机器全局的 LuaRocks 安装，`.toolcache/` 已删除；本文其余决策（busted spec
> 取代仓内工具链、质量门禁移交 dsh-uml-viewer）仍然有效。

仓库此前自带一整套质量工具链：`tools/cli.lua` 一个封闭命令表分发六个命令，仓库根上五个
验收包装脚本，外加 Gherkin 规格、属性测试、覆盖率、CRAP 和架构门禁。这些不是库的行为，
它们把仓库根和文档都变成了工具链的说明书——消费方只需要 `src/spoke/`。

## 决策

- **仓内质量工具链删除**：`tools/` 的命令表与六个命令包、共享 foundation、验收宿主包装、
  CRAP / 架构入口，以及根目录五个包装脚本（Gherkin 解析器、入口生成器、IR 重复检查器、
  Gherkin 变异器、验收 runner worker）和 `scripts/`。空目录不留下。
- **Gherkin 验收与属性测试删除**：`features/`、`acceptance/`、`tests/acceptance/`、
  `tests/property/`，连同钉命令表和 runner worker 的测试。被删验收步骤做过的那两条断言
  （修剪路径不存在、库门面可加载）不补测：树的状态用眼睛看，不用测试看。
- **单元测试改写为 busted spec**：21 个库测试文件、263 个测试函数原地改写
  （`*_test.lua` → `*_spec.lua`），用 `describe` / `it`，不再构造 `Test*` 全局表。
  每个 spec 断言的外部行为与它替换掉的测试一致；库本身不新增测试专用入口。
  （issue 记作 22 个文件：第 22 个是 `tests/run.lua`，它是跑器而不是测试文件，随
  runner 一并删除。）
- **busted 与依赖装进仓库本地工具树**：busted 2.2.0（rockspec 声明 `lua >= 5.1`）及其
  依赖装在 `.toolcache/luarocks`（`.gitignore` 已排除），rock 源码不入库。
- **`.busted` 是唯一的运行配置**：把 Lua 路径指向仓库根（spec 以仓库根相对 require 库
  模块），并选中 spec 文件；没有自建 runner 脚本。
- **CRAP、变异、重复结构归 dsh-uml-viewer**：仓库只提交 `uml-quality.json`
  （`version: 1` + 空 `standardTools` 对象）。这个 viewer 版本（1.1.0）拒绝把 scope 和
  forwarded args 放进 `standardTools`（按名字报错）；空对象即选择默认——带覆盖率的
  whole-tree CRAP、全量变异、默认阈值的重复结构、业务树为仓库根、测试目录由 viewer 自己
  跳过。不设 source-root 覆盖。
- **覆盖率由 busted 的 LuaCov 集成产生**：根目录的 `.luacov` 配置文件删除，LuaCov 设置不再
  散落在仓库里。
- **不提交 diagram policy**：viewer 的 diagram 命令找不到策略会继续失败，三道质量命令不需要
  它；UML 布局是与质量门禁分开的决策。
- **`CLAUDE.md` 与空 `skills-lock.json` 删除**：前者只有一行指向 `AGENTS.md`，后者是
  空 skill map，两者都没有引用。

## Considered Options

- **保留仓内工具链，让 viewer 只读结果** — 两套质量门禁会同时存在并各自漂移，命令表还会
  继续定义仓库根的形态。已否决。
- **保留 Gherkin 验收作为行为契约** — 单元测试已经断言同样的行为，feature 文件只是第二份
  要同步维护的契约，而验收流水线的依赖不再有人安装。已否决。
- **把 busted 装进全局 LuaRocks** — 贡献者的机器状态会变成隐式依赖。已否决：工具树跟着
  checkout 走。
- **在 `standardTools` 里写 scope / forwarded args** — 这版 viewer 按名字拒绝这些键。
  已否决。

## Consequences

- 仓库根只剩库、文档和单元测试：`.gitignore`、`.busted`、`AGENTS.md`、`CONTEXT.md`、
  `README.md`、`docs/`、`src/`、`tests/`、`uml-quality.json`。
- `src/spoke/` 未变，submodule pin 与部署拷贝照常解析同一批模块。
- 跑单元测试只有一条命令：`.toolcache/luarocks/bin/busted`；贡献者需要先装一次工具树。
- `docs/toolchain.md` 删除，README 只讲 busted 的调用方式；端口规格的测试映射与
  test-porting audit 改为 busted 的说法。
- `.gitignore` 去掉生成的验收产物，加上 `.metrics/`（viewer 的指标目录）与 `target/`
  （覆盖率缓存目录）；工具树和临时目录继续忽略。
- 覆盖不补：上游未移植的用例、被删验收步骤断言的东西都保持现状。本次改写的目标是让套件跑
  在新框架上，不是提高覆盖率。
- viewer 的 whole-tree 默认把这个工具树也当成业务代码（`.toolcache/` 不在它的跳过名单里），
  所以 CRAP 与变异的快照里会同时出现 rock 源码；排除它是 viewer 侧的 source-root / exclude
  决策，本仓库按要求不设覆盖。
- 变异测试报告幸存者是发现，不是本次改写的失败。

来源：GitHub issue #16。
