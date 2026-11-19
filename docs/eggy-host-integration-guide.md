# 蛋仔 SE 宿主接入指南

把 spoke 引入一个蛋仔 SE（世界编辑器）项目的通用步骤。决策依据见
`docs/adr/0009-package-layout-common-packages.md`（落位与门面）与
`docs/adr/0013-consumer-selected-distribution.md`（submodule / 纯拷贝与同步契约）；使用姿势（Auto/Manual 树、
EUI 场景）见 `docs/integration-best-practices.md`。

## 宿主约束（为什么只能物理落位）

SE 的 Lua 沙盒（《工坊手册》`/manual/se/lua/01-project-setup-and-entrypoints.html` 白名单表，
加本仓 `docs/research/eggy-u5-lua-runtime.md`、`docs/research/se-host-capabilities.md`）：

- **移除了 `package` 库**（连同 `io`、`os`、`debug`）——宿主侧没有 `package.path` 可配置。
- **`require` 只允许加载脚本工程目录下的 Lua 模块**，且必须带目录前缀、不带 `.lua` 后缀、**不能跨端**
  （`server` 不能 require `client`，反之亦然）。端目录是 `data` / `common` / `client` / `server`，
  **spoke 必须落在 `common/` 下才能被双端 require**。
- 开发者模式只在 PC 编辑器内试玩时有效，手机版编辑器与发布后的地图都无效——游戏逻辑不能依赖它。

因此无论源码通过 submodule 还是纯拷贝获取，运行时接入都必须把库文件物理落位到消费方工程目录树的 `common/packages/spoke/`。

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

### 1. 选择分发方式并固定上游 SHA

使用 submodule 时，把它作为拷贝源：

```powershell
git submodule add https://github.com/qinyuanj/spoke.git vendor/spoke
git submodule update --init
```

挂在哪个目录无所谓（`vendor/spoke` 只是惯例）——运行时只认消费方工程或部署树里的
`common/packages/spoke/`。submodule 指针负责记录完整上游 commit SHA。

使用纯拷贝时，从指定的上游 commit 整包复制交付内容，并在消费方版本台账里记录同一个完整
SHA。纯拷贝同样要保持来源可追踪；不能把手工挑文件或本地修改当作升级方式。

两种方式都必须让核心包、使用时的宿主包与技能来自同一次同步、同一个 SHA。技能可镜像到
消费方自己的 agent skills 目录，内容逐字一致，但不进入宿主部署树。

### 2. 整包镜像包与技能

把上游 `common/packages/spoke/` 按字节镜像到消费方工程或部署树的相同路径。Windows 原生
做法可以用 `robocopy /MIR`：它清除目标中的多余文件再镜像，按字节复制，不做文本转换。

最小片段以 submodule 为例；纯拷贝把拷贝源换成实际的上游检出目录：

```lua
-- 把 <upstream>/common/packages/spoke 镜像到 <deploy_target>/common/packages/spoke
local function mirror(src, dst)
  local ok, _, code = os.execute(
    'robocopy "' .. src .. '" "' .. dst .. '" /MIR /NFL /NDL /NJH /NJS /NP')
  if ok then return true end
  -- robocopy 的退出码 0-7 都是成功（含"有文件被复制"），8 及以上才是失败
  return type(code) == "number" and code < 8
end

assert(mirror("vendor/spoke/common/packages/spoke", target .. "/common/packages/spoke"))
```

要点与具体脚本写法无关：

- **镜像，不是合并**——`/MIR` 先重置 `common/packages/spoke/` 目标目录，否则库里删掉/改名的
  文件会在部署树里残留成幽灵模块。
- **byte 拷贝**——不做编码/换行转换，拷完即部署源的真值；仓库换行由 `.gitattributes` 钉成
  LF，所以宿主收到的是 LF 源码（ADR 0010）。
- **要用宿主层就多一条**——`spoke_eggy` 是第二个包（[ADR 0012](adr/0012-host-package-outside-the-core.md)），
  只在需要「面板 / manager 随 Unit 销毁自动拆树」时才镜像 `common/packages/spoke_eggy/`；
  不用它就不拷，核心包不受影响。
- **技能同源但不部署**——整包镜像 `.agents/skills/spoke/`（含 references 与 evals），清除旧文件；
  消费方可以改变副本所在目录，不能改写副本内容。包或技能需要变化时回上游修改再同步。

### 3. 版本纪律：上游 commit SHA 即版本

不打 semver tag、不维护 CHANGELOG 对齐。submodule 由指针记录 SHA；纯拷贝由消费方版本台账
记录完整 SHA。升级就是选定新 commit，在同一次变更里更新指针或台账，并重拷核心包、使用的
宿主包与技能；同步后做字节差异核对。当前单一消费方、一条 main 分支，没有跨版本协调成本；
将来出现多消费方时再议 tag。

## 宿主层：面板与 manager 怎么挂 `spoke_eggy`

`common/packages/spoke_eggy/` 是与核心包平级的 SE 宿主层，形状照上游 `SpokeBehaviour`：
你只写 `init`，树的生命周期、日志前缀与一个 `is_alive` 由包代劳（分层理由与它不做的三件事见
[ADR 0012](adr/0012-host-package-outside-the-core.md)）。

```lua
local spoke_eggy = require("common.packages.spoke_eggy.api")

-- 面板：一次挂载，一句 init
function FishingPanel.mount(unit)
  return spoke_eggy.behaviour(unit, function(s, self)
    local roster = s:dock("roster")
    s:effect(function(tick)
      -- 用 block 自己的 builder：init 的那个在 init 返回后就密封了
      if tick:d(self.is_alive) then
        -- 读 State / 写 Dock
      end
    end)
  end, { name = "FishingPanel" })
end

-- manager 同理：一棵 Auto 树挂在一个 Unit 上，显式结束时 manager:dispose()
local manager = spoke_eggy.behaviour(world_unit, function(s, self)
  -- ...
end, { name = "RoundManager" })
```

要点：

- **树名**：`options.name` > `Unit.Name` > `"SpokeBehaviour"`，后缀 `:SpokeTree`。客户端 Unit 的
  `Name` 可能是空串，重要面板请显式传 `name`。
- **返回的 handle**：`b.root` 是那棵 `SpokeTree`（可读 `b.root.fault`）；`b.is_alive` 是
  `State<boolean>`；`b:dispose()` 幂等，拆树并断开 `Destroying`。
- **`is_alive` 只覆盖显式销毁**（含父 Unit 被销毁的级连），**不覆盖关局**：关局时引擎不触发
  `Destroying`，所以本包收不到关局回调，别把关局清理挂在这上面；关局后的 VM 寿命与树回收仍未取证。
- **init 出错不抛给宿主**：故障记在 `b.root.fault`，日志带树名前缀转发回 `SpokeError.log`。
- **不给 Manual 树**：要分帧推进就 `SpokeTree.spawn_manual` + 自己连 `Destroying`，节拍用
  `RunService.Heartbeat`，见 `docs/integration-best-practices.md`。
- **不需要 Unit 生命周期就别用它**：那就是 `SpokeTree.spawn`。

## 第一个实例：monopoly

monopoly 是本指南的第一个消费方实例：
它的部署链路已经把 `src/` 整树 byte 镜像到 Windows 侧 Eggy 目录；接入只需在挂
submodule 后，给自己的部署拷贝清单加一条 `common/packages/spoke/` 镜像。**monopoly 的迁移本身不在本
effort 范围内**（它仍在原点版宿主上；见 wayfinder map 的 Out of scope），此处仅作为机制示例。
