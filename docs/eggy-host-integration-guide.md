# 蛋仔 SE 宿主接入指南

把 spoke 引入一个蛋仔 SE（世界编辑器）项目的通用步骤。决策依据见
`docs/adr/0009-package-layout-common-packages.md`（落位与门面）与
`docs/adr/0005-distribution-submodule-deploy-copy.md`（submodule + 部署拷贝机制）；使用姿势（Auto/Manual 树、
EUI 场景）见 `docs/integration-best-practices.md`。

## 宿主约束（为什么只能物理落位）

SE 的 Lua 沙盒（《工坊手册》`/manual/se/lua/01-project-setup-and-entrypoints.html` 白名单表，
加本仓 `docs/research/eggy-u5-lua-runtime.md`、`docs/research/se-host-capabilities.md`）：

- **移除了 `package` 库**（连同 `io`、`os`、`debug`）——宿主侧没有 `package.path` 可配置。
- **`require` 只允许加载脚本工程目录下的 Lua 模块**，且必须带目录前缀、不带 `.lua` 后缀、**不能跨端**
  （`server` 不能 require `client`，反之亦然）。端目录是 `data` / `common` / `client` / `server`，
  **spoke 必须落在 `common/` 下才能被双端 require**。
- 开发者模式只在 PC 编辑器内试玩时有效，手机版编辑器与发布后的地图都无效——游戏逻辑不能依赖它。

因此接入机制只有一个：**把库文件物理拷进消费方工程目录树的 `common/packages/spoke/`**。

**版本取证**：SE 手册未声明 Lua 版本，沙盒实测 Lua 5.4（真机 `print(_VERSION)`，见
`docs/research/se-sandbox-probe-evidence.md`）；库只用到 5.3 起的语言特性（位运算、
`math.maxinteger`），最低要求写作 ≥5.3。**接入前先在试玩里 `print(_VERSION)` 取证**。

## 落位约束：固定 `common/packages/spoke/`

spoke 内部所有 `require` 硬编码 `common.packages.spoke.` 前缀（仓库根即模块根），所以库在
任何消费方都必须落在其 require 根的 `common/packages/spoke/` 处。它与消费方自己的
`common/packages/<包>/` 平级共存，互不冲突。

接入后业务代码这样用：

```lua
local spoke = require("common.packages.spoke.api")           -- 门面，公共面 13 类
local State = require("common.packages.spoke.reactive.state")   -- 深 require 也不封
```

## 接入步骤

### 1. 挂 git submodule

```powershell
git submodule add https://github.com/qinyuanj/spoke.git vendor/spoke
git submodule update --init
```

挂在哪个目录无所谓（`vendor/spoke` 只是惯例）——运行时只认部署树里的
`common/packages/spoke/`，submodule 目录只是拷贝源。

### 2. 部署脚本加一步拷贝

在消费方的部署脚本里，把 submodule 的 `common/packages/spoke/` 按字节镜像拷进部署树的
`common/packages/spoke/`。Windows 原生做法就是一条 `robocopy /MIR`：它先清目标再镜像，
按字节复制，不做任何文本转换。

最小片段（Windows 原生；monopoly 的完整实现更全，需要时可照搬）：

```lua
-- 把 <submodule>/common/packages/spoke 镜像到 <deploy_target>/common/packages/spoke
local function mirror(src, dst)
  local ok, _, code = os.execute(
    'robocopy "' .. src .. '" "' .. dst .. '" /MIR /NFL /NDL /NJH /NJS /NP')
  if ok then return true end
  -- robocopy 的退出码 0-7 都是成功（含"有文件被复制"），8 及以上才是失败
  return type(code) == "number" and code < 8
end

assert(mirror("vendor/spoke/common/packages/spoke", target .. "/common/packages/spoke"))
```

要点只有两条，与具体脚本写法无关：

- **镜像，不是合并**——`/MIR` 先重置 `common/packages/spoke/` 目标目录，否则库里删掉/改名的
  文件会在部署树里残留成幽灵模块。
- **byte 拷贝**——不做编码/换行转换，拷完即部署源的真值；仓库换行由 `.gitattributes` 钉成
  LF，所以宿主收到的是 LF 源码（ADR 0010）。

### 3. 版本纪律：submodule SHA 即版本

不打 semver tag、不维护 CHANGELOG 对齐——`git submodule` 锁定的 SHA 就是版本号。
升级 = 在消费方 repo 里把 submodule 指到新 commit 并提交。当前单一消费方、一条
main 分支，没有跨版本协调成本；将来出现多消费方时再议 tag。

## 第一个实例：monopoly

monopoly 是本指南的第一个消费方实例：
它的部署链路已经把 `src/` 整树 byte 镜像到 Windows 侧 Eggy 目录；接入只需在挂
submodule 后，给自己的部署拷贝清单加一条 `common/packages/spoke/` 镜像。**monopoly 的迁移本身不在本
effort 范围内**（它仍在原点版宿主上；见 wayfinder map 的 Out of scope），此处仅作为机制示例。
