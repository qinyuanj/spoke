# 蛋仔宿主接入指南

把 spoke 引入一个蛋仔（Eggy Party）UGC 项目的通用步骤。决策依据见
`docs/adr/0009-package-layout-common-packages.md`（落位与门面）与
`docs/adr/0005-distribution-submodule-deploy-copy.md`（submodule + 部署拷贝机制）；使用姿势（Auto/Manual 树、
EUI 场景）见 `docs/integration-best-practices.md`。

## 宿主约束（为什么只能物理落位）

蛋仔宿主的 Lua 沙盒（monopoly/docs/reference/eggy/guide/env.md，eggy-vendor 真源）：

- **移除了 `package` 库**（连同 `io`、`os`、`debug`）——宿主侧没有 `package.path`
  可配置。
- **`require` 只允许加载项目 `script` 目录下的 Lua 模块**——模块能否被加载完全
  取决于文件是否物理存在于 script 目录树内。
- 开发者模式（`LuaAPI.enable_developer_mode()`）虽解除部分限制，但只在 PC 编辑器
  试玩时有效，游戏逻辑不能依赖它。

因此接入机制只有一个：**把库文件物理拷进消费方项目的 script 目录树**。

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

```sh
git submodule add http://lzxsvn:3000/qinyuanj/spoke.git vendor/spoke
git submodule update --init
```

挂在哪个目录无所谓（`vendor/spoke` 只是惯例）——运行时只认部署树里的
`common/packages/spoke/`，submodule 目录只是拷贝源。

### 2. 部署脚本加一步拷贝

在消费方的部署脚本里，把 submodule 的 `common/packages/spoke/` 按字节镜像拷进部署树的
`common/packages/spoke/`。参照 monopoly `tools/packages/ops/deploy.lua` 的姿势：目标目录先重置
（或 robocopy `/MIR` 镜像），再逐文件 byte 拷贝（`io.open` 二进制模式，分块写），
不做任何文本转换。

最小片段（纯 Lua 5.4 标准库，Windows/POSIX 通吃；monopoly 的完整实现还含
robocopy `/MIR` 增量镜像与 WSL 互操作，需要时可照搬）：

```lua
-- 把 <submodule>/common/packages/spoke 镜像到 <deploy_target>/common/packages/spoke
local function copy_dir(src, dst)
  os.execute("mkdir -p '" .. dst .. "'")          -- Windows: mkdir（ deploy.lua 有平台分支）
  for entry in io.popen("ls -A '" .. src .. "'"):lines() do
    local s, d = src .. "/" .. entry, dst .. "/" .. entry
    local f = io.open(s, "rb")
    if f then
      local out = assert(io.open(d, "wb"))
      out:write(f:read("*a"))
      out:close()
      f:close()
    else
      copy_dir(s, d)  -- 目录
    end
  end
end

-- 先清旧树再镜像，保证删除的文件不残留（等价 deploy.lua 的 reset + 递归拷贝）
os.execute("rm -rf '" .. target .. "/common/packages/spoke'")
copy_dir("vendor/spoke/common/packages/spoke", target .. "/common/packages/spoke")
```

要点只有两条，与具体脚本写法无关：

- **镜像，不是合并**——先重置 `common/packages/spoke/` 目标目录（或 robocopy `/MIR`），否则库里
  删掉/改名的文件会在部署树里残留成幽灵模块。
- **byte 拷贝**——不做编码/换行转换，拷完即部署源的真值。

### 3. 版本纪律：submodule SHA 即版本

不打 semver tag、不维护 CHANGELOG 对齐——`git submodule` 锁定的 SHA 就是版本号。
升级 = 在消费方 repo 里把 submodule 指到新 commit 并提交。当前单一消费方、一条
main 分支，没有跨版本协调成本；将来出现多消费方时再议 tag。

## 第一个实例：monopoly

monopoly（`/Users/billyq/Dev/work/gitea/monopoly`）是本指南的第一个消费方实例：
它的部署链路已经把 `src/` 整树 byte 镜像到 Windows 侧 Eggy 目录；接入只需在挂
submodule 后，给自己的部署拷贝清单加一条 `common/packages/spoke/` 镜像。**monopoly 的迁移本身不在本
effort 范围内**（见 wayfinder map 的 Out of scope），此处仅作为机制示例。
