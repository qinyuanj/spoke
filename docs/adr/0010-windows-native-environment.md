# 开发环境按 Windows native 处理：单平台立场、命令口径与换行纪律

本仓库此前按 macOS 写成：文档里的命令是 POSIX 形式，路径是 `/Users/<name>/…`，换行靠
每台机器的 `core.autocrlf` 决定。唯一开发机与蛋仔宿主都是 Windows，于是这些文字在本机上
要么跑不起来，要么指向不存在的路径。

## 背景（实测事实）

- 库源码**零平台假设**：`common/` 下没有 `os.execute` / `io.popen` / `os.getenv` /
  `/tmp`。平台耦合全部集中在文档与工具调用方式上。
- 文档写的 `.toolcache/luarocks/bin/busted` 在 Windows 上不存在（只有 `busted.bat`），
  而它在 4 个文件里被当作唯一跑步命令。
- 仓内工具树是 busted **2.2.0-1**，机器全局是 **2.3.0-1**，两者已在漂移；仓内树根本没有
  `luacov`，所以"覆盖率由 busted 的 LuaCov 集成产生"这条在仓内树下**不可复现**，在全局树下
  可复现（`busted --coverage` 实测通过）。
- 工作区换行在动手前已是 **52 个 CRLF / 26 个 LF** 的混合状态，而部署是按字节镜像进宿主的。
- 接入指南自称"Windows/POSIX 通吃"，示例代码却是 `mkdir -p` / `ls -A` / `rm -rf`。
- 全仓库无 CI。

## 决策

- **Windows 是唯一受支持环境**。不保留"Windows-first + POSIX 说明"的双口径，也不承诺
  WSL / Git-Bash 可用。
- **命令口径是 PowerShell 7**：命令块内用反斜杠；含 `@`、`$`、`;` 的参数一律加引号
  （例如 `--add-assignee '@me'`）；其他 shell 只在 README 里被一句带过。
- **工具链改为机器全局**：Lua 5.4.6 + LuaRocks 3.12.2 + busted 2.3.0-1 + luacov。删除仓库
  本地工具树 `.toolcache/`；`.gitignore` 保留该条目作防御。
- **换行由 `.gitattributes` 钉死**：`* text=auto eol=lf`，`*.bat` / `*.cmd` 为 CRLF；
  无 BOM。仓库与工作区同为 LF，所以"跑测试的字节"就是"部署进宿主的字节"。
- **机器绝对路径不进仓库**：外部仓库只写 URL；确需指本地克隆时用 `<placeholder>`。
- **部署示例改成 Windows 原生**：一条 `robocopy /MIR` 同时满足"先重置再镜像"与"字节拷贝"，
  取代此前 40 行自造递归拷贝。
- **无 CI**：验证纪律写进 `AGENTS.md`（`busted` 必须 0 failures / 0 errors），README 记
  实测基线。

## Considered Options

- **Windows-first（保留可选 POSIX 说明）** — 否决：从来没有第二个使用者，"通吃"这句正是三条
  POSIX 命令藏身的原因；双口径就是漂移的来源。
- **保留仓内工具树（ADR 0008 的选择）** — 推翻：树里没有 luacov，覆盖率在树下不可复现；
  树里 2.2.0 与全局 2.3.0 已经分叉。用版本记录换取 hermetic 性，而不是留一份没人执行的副本。
- **同时给 cmd 与 PowerShell 两套命令** — 否决：没有一种形式能在两边逐字相同（`cmd` 里
  `.bat` 可直接执行，pwsh 里需要 `& .\`），双口径本身就是新的漂移面。
- **保留 macOS 绝对路径** — 否决：那是别人的机器，本机既没有该用户，也没有那两个克隆。
- **不设 `.gitattributes`** — 否决：`core.autocrlf` 让每台机器的字节形态不同，而部署按字节
  镜像，于是"部署了哪份字节"取决于谁的机器。

## Consequences

- 贡献者需要自备 Lua 5.4 与全局 busted；仓库不再自带工具链。这两项在 README 里写清版本。
- dsh-uml-viewer 的 whole-tree CRAP / 变异快照不再把 rock 源码当业务代码——ADR 0008 记过的
  那个副作用随 `.toolcache/` 一起消失。
- 历史文档（ADR 0007、ADR 0008、`docs/research/`、`docs/test-porting-audit.md`）正文里的
  `.toolcache/luarocks/bin/busted` **保持原样**，按本文读作 `busted`；只有 ADR 0008 的
  "工具树"一节被本文取代。
- 无 CI：套件的绿是人工或 agent 跑出来的，`AGENTS.md` 把这步写成了开工纪律。
- 库源码不受影响：`common/` 一个字节都没变；换行重规范化只作用于工作区与索引的形态。
- 蛋仔宿主拿到的是 LF 源码：部署按字节镜像，不再依赖谁的机器把换行转成了什么。
