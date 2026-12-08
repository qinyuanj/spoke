# 蛋仔派对 · 世界编辑器（SE / U5 创作者平台）Lua 运行环境

**调研目标**：以《工坊手册》第 1 章「Lua 运行环境（与原点版的差异）」为纲，核实 SE（状态同步 / 世界编辑器）Lua 运行环境的语言版本、标准库裁剪、与原点版（帧同步编辑器）的差异、模块加载机制、双端与逻辑帧语义、日志与栈追踪表现，并记录无法从一手手册确认的部分。

**调研日期**：2026-11-19（Asia/Shanghai）
**一手来源**：工坊手册（VitePress 构建），站点根 `https://u5-creator.s3.game.163.com/manual/`
**抓取方式**：`curl` 取整页 HTML 后用正则提取 `<main>` 正文（表格按 `tr/td` 还原为 `| ` 分隔）。该页 HTML 315 KB，前 100 KB 全是侧边栏导航，`web_fetch` 会在 100000 字符处截断拿不到正文，故未使用。

> **姊妹笔记**：本文只回答「SE 的 Lua 环境是什么形状」。宿主**能力**（帧节拍、时间源、日志通道、等待原语）以及「spoke 到底需要哪几项」的逐项裁决，见 `docs/research/se-host-capabilities.md`。

---

## 0. 来源清单

| 代号 | URL | 用途 |
|---|---|---|
| **[S1]** | <https://u5-creator.s3.game.163.com/manual/se/lua/01-project-setup-and-entrypoints.html> | 必读：第 1 章，含「Lua 运行环境（与原点版的差异）」整节 |
| **[S2]** | <https://u5-creator.s3.game.163.com/manual/se/lua/00-from-editor-to-se-lua.html> | 第 0 章：世界版 / SE 定位、与原点版的关系 |
| **[S3]** | <https://u5-creator.s3.game.163.com/manual/se/lua/02-objects-properties-coordinates-enums.html> | 第 2 章：坐标系、全局构造器、逻辑帧 30fps |
| **[S4]** | <https://u5-creator.s3.game.163.com/manual/se/lua/03-world-client-server-loop.html> | 第 3 章：统一世界、双端模型、逻辑帧时序 |
| **[S5]** | <https://u5-creator.s3.game.163.com/manual/se/lua/06-events-task-timer.html> | 第 6 章：事件、Timer、Task、协程 |
| **[S6]** | <https://u5-creator.s3.game.163.com/manual/se/lua/21-testing-debugging-qa.html> | 第 21 章：editor-cli 跑测、日志、栈追踪 |
| **[S7]** | <https://u5-creator.s3.game.163.com/manual/se/lua/release-status.html> | 发布说明、适用环境与验证范围 |
| **[S8]** | <https://u5-creator.s3.game.163.com/manual/se/lua/README.html> | SE Lua 系列总览、代码块约定 |
| **[S9]** | <https://u5-creator.s3.game.163.com/manual/se/lua/beginner/help/lua-basics.html> | Lua 速查：「不要从普通 Lua 教程直接搬进来的内容」 |
| **[S10]** | <https://u5-creator.s3.game.163.com/manual/se/lua/beginner/help/troubleshooting.html> | 按现象排错：改代码无变化、nil 报错 |
| **[S11]** | <https://u5-creator.s3.game.163.com/manual/se/lua/beginner/help/scene-setup.html> | 工程 / 同步 / 试玩 三处同步、code push 流程 |
| **[S12]** | <https://u5-creator.s3.game.163.com/manual/pc_md/lua/lua_environment.html> | **原点版**《Lua环境》：库裁剪、语法变更、开发者模式、math 库 |
| **[S14]** | <https://u5-creator.s3.game.163.com/manual/se/lua/22-capstone-projects.html> | 第 22 章：Capstone 六文件工程、数值守卫写法 |
| **[S13]** | <https://u5-creator.s3.game.163.com/manual/pc_md/lua/lua_profile.html> | **原点版**《性能评估》：debug.start_profile 等（SE 侧无对应页） |

锚点到必读小节：**[S1] `#lua-运行环境-与原点版的差异`** → <https://u5-creator.s3.game.163.com/manual/se/lua/01-project-setup-and-entrypoints.html#lua-运行环境-与原点版的差异>

> **已有结论不重复**：本仓 `docs/eggy-host-integration-guide.md` 的「宿主约束」一节已记录同一组事实（移除 `package` 连同 `io`/`os`/`debug`、`require` 只加载 script 目录、开发者模式仅 PC 编辑器试玩有效），其真源标为 `monopoly/docs/reference/eggy/guide/env.md`（本机未检出该路径）。本笔记只补手册侧的原文出处，以及**版本、表键、math 库**这三处此前没有落地的差异。

> 注意版本前缀：SE 教程与 Editor API 在 `/manual/se/...`，原点版（PC 版 / 帧同步）文档在 `/manual/pc_md/...`。两套是**并行**的两套编辑器，不是新旧版本关系 —— [S2]「世界版 / SE 的定位」原文：「世界版是在原有 PC 版地图编辑器（原点版）基础上开发的特化型编辑器。它不是原点版的升级或替代，而是与原点版并行存在的另一套创作工具。」

---

## 1. 结论速览

| 问题 | 结论 | 依据强度 |
|---|---|---|
| Lua 版本（5.1 / 5.3 / 5.4 / LuaJIT） | **手册未声明，未在手册中确认** | 全站检索无命中，见 §5 |
| 是否移除了 `io` / `os` / `package` / `debug` | 是，四个库全部不可用，且「与原点版（帧同步）一致」 | 原文明确 [S1] |
| `load` / `loadstring` | 手册白名单未列出；**未在手册中确认** | 缺失即未公开 |
| `require` | 保留，但「仅限加载脚本工程目录下的其他 Lua 模块」，必须带目录前缀 | 原文明确 [S1][S8] |
| `coroutine` | 保留（「协程标准库」），但入门异步**推荐** Task 服务 | 原文明确 [S1][S5] |
| `string` / `table` / `utf8` / `math` | 保留入口（成员范围以目标运行包为准） | 原文明确 [S1] |
| `string.format` / `math.random` | 未逐成员声明；`math.random` 在教程代码中被实际使用 | 间接 [S5][S14] |
| 与原点版的核心差异 | 只有一项总述：**「在语言特性与 math 库上，世界编辑器不做原点版那样的定制」** | 原文明确 [S1]，细节需由 [S12] 反推 |
| 执行时限 / 内存上限 / 每帧预算 / 特性开关 | **未在手册中确认**（SE 系列无对应页面；原点版有《性能评估》） | 见 §14 |
| 逻辑帧频率 | 约 30 fps，实际间隔有波动，应按 `deltaTime` 推进 | 原文明确 [S3][S4] |
| 热重载 | 手册主张「先停止试玩 → 改代码 → 同步 → 重新试玩」；**会话内热重载未在手册中确认** | 见 §11 |

---

## 2. 必读节逐条：「Lua 运行环境（与原点版的差异）」

### 2.1 小节结构（先说清楚：它只有一个 h3）

该 h2 小节 ***只有 1 个 h3 子节***，标题为「库的裁剪（与原点版共通）」。**没有**独立的「表键」「math 库」小节。

而本章「你会学到什么」却列了三项：

> 「世界编辑器的 Lua 运行环境与原点版有哪些差异（库裁剪、表键、math 库）。」
> —— [S1] 第 1 章「你会学到什么」

也就是说：**表键与 math 库的差异，正文只由一句总述带过，没有展开**。任何针对这两点的细节结论都必须从 [S12]（原点版《Lua环境》）反推，并标注为推导 —— 本文 §4 严格区分「原文」与「推导」。

### 2.2 总述原文（全节唯一的差异陈述）

> 「世界编辑器的脚本同样运行在安全沙盒中，出于安全考虑裁剪了部分标准库。这部分裁剪与原点版（帧同步）一致；但在语言特性与 math 库上，世界编辑器不做原点版那样的定制。」
> —— [S1] §Lua 运行环境（与原点版的差异）

拆成三句可执行的话：

1. SE 脚本 **同样跑在安全沙盒里**（不是桌面 Lua）。
2. **标准库裁剪与原点版一致** —— 这是「同」的一面，唯一被展开的部分。
3. **语言特性（含表键）与 math 库不做原点版式定制** —— 这是「异」的一面，只有这一句。

### 2.3 同：被移除的标准库（原文）

> 「以下标准库被移除，脚本中不能使用：`io`、`os`、`package`、`debug`」
> —— [S1] §库的裁剪（与原点版共通）

与原点版逐字对照，[S12] §主要变更 → §1. 库的变更 → §移除的库 列出的正是同一组：`io`、`os`、`package`、`debug`。**完全一致，无增无减。**

[S9] 用另一种说法重复了一次（面向零基础读者）：

> 「SE 使用受控运行环境，不提供常见桌面 Lua 的 `io`、`os`、`package`、`debug` 库。不能通过写文件、读取系统目录或加载外部包替代游戏 API。」
> —— [S9] §不要从普通 Lua 教程直接搬进来的内容

**推论（工程含义）**：日志不能写文件、不能读环境变量、不能装第三方 rock、不能用 `debug` 做断点/反汇编。第 21 章的日志只能走 `print` → 编辑器输出窗口 / `log_file`（见 §13）。

### 2.4 白名单表（[S1] 原文 13 行，两列）

原文引导句：

> 「全局变量、函数和标准库按白名单管理。下面只列本教程会直接用到的常用入口，不宣称是运行包的完整清单；具体可用范围仍以目标运行包和当前开发助手提示为准。旧 Lua 教程里出现、但目标环境没有提供的库或函数不能直接照搬。」

| 全局变量/函数 | 限制（原文） |
|---|---|
| `_VERSION` | 无 |
| `error` / `assert` | 无 |
| `ipairs` / `pairs` / `next` | 无 |
| `pcall` / `xpcall` | 无 |
| `tostring` / `tonumber` / `type` | 字符串转数字失败时 `tonumber` 返回 `nil`，使用前要准备默认值 |
| `select` | 无 |
| `coroutine` | 协程标准库；入门异步优先使用第 6 章的 Task 服务 |
| `require` | 仅限加载脚本工程目录下的其他 Lua 模块 |
| `setmetatable` | 不可使用 `__mode` 和 `__gc` 域 |
| `getmetatable` | 仅可获取 table 的 metatable |
| `traceback` | 等价于 `debug.traceback` |
| `print` | 无 |
| `string` / `table` / `utf8` / `math` | 保留的标准库入口；具体成员仍以目标运行包为准 |

### 2.5 「无」怎么读

表头是 **「全局变量/函数 | 限制」**，所以第二列的「无」= **无额外限制**（可按标准 Lua 语义使用），不是「无此符号」。证据链：

- 若 `_VERSION` 不可用，不会放进取用清单的第一行；
- `error`/`assert`/`pcall`/`xpcall`/`print` 在 [S1][S6] 的示例代码里被大量直接使用（如 [S6] 的 `pcall(function() ... end)`、`error` 语义的 `return` 保护分支）；
- 唯一写了具体限制的两行（`tonumber` 失败返回 `nil`、`setmetatable` 禁用 `__mode`/`__gc`）证明该列表达的是「限制」，不是「存在性」。

### 2.6 与原点版白名单的可见差异（观察，非结论）

[S12] §支持的全局变量/函数 列出：`_VERSION`、`error`、`assert`、`ipairs`、`pairs`、`next`、`pcall`、`tostring`、`type`、`xpcall`、`select`、`require`、`setmetatable`、`getmetatable`、`traceback`、`print`。

**该清单里没有 `tonumber`**，而 SE 的白名单是 `tostring / tonumber / type` 三者并列。这可能是原点版文档的列举遗漏（其列表也显然不完整），**不能据此断定原点版没有 `tonumber`** —— 记为「文本差异，未在手册中确认其运行时含义」。

---

## 3. 异：语言特性（表键）

### 3.1 原点版基线（[S12] §2. 语法变更，原文三条）

> 「2. 语法变更
> - 不支持字符串和数字类型间的隐式转换
> - 表的键只能是数字或字符串
> - 使用 `dict()` 创建支持其他类型键的字典」

配例子（原文）：

```lua
local map = dict()
local key = {}
map:set(key, 1234)
assert(map:get(key) == 1234)
for _, kv in ipairs(map:keyvalues()) do
  print("K: " .. tostring(kv[1]) .. "V: " .. tostring(kv[2]))
end
-- 使用 keys() 和 values() 方法获取键和值列表
```

即：**原点版把 Lua 的 table 键收缩为「数字或字符串」**，想要对象/table 作键必须换成引擎自带的 `dict()` 容器（自带 `set/get/keys/values/keyvalues`）。

### 3.2 原点版还有「开发者模式」可以解除表键限制（[S12] §开发者模式）

> 「在PC编辑器内试玩时可开启开发者模式,解除部分限制：`local success = LuaAPI.enable_developer_mode()`」
>
> 开发者模式特性：内置 LuaSocket 库 / **解除表键类型限制** / 允许使用 `io` 库 / 允许使用 `debug` 库（包含原生 debug 库的功能，并额外提供了若干性能评估 API）
>
> 「特别注意，开发者模式只能在PC编辑器内试玩时开启！在手机版蛋仔编辑器，以及发布后的地图内都是无效的。您开发的游戏逻辑不能依赖这个模式中的功能!」

### 3.3 SE 侧对应结论

- **原文**：「但在语言特性与 math 库上，世界编辑器不做原点版那样的定制。」（[S1]）
- **推导（明确标注）**：既然 SE 不做该定制，则 ① 不应存在「表的键只能是数字或字符串」这条收缩；② 不应需要、也不应存在 `dict()`；③ 不应存在 `LuaAPI.enable_developer_mode()` 开发者模式。
- **检索佐证**：在全部 13 份 SE 教程/帮助/发布页纯文本中检索 `dict(`、`开发者模式`、`LuaAPI.enable_developer_mode` —— **均为 0 命中**；`LuaAPI` 仅出现 2 次，且都是「旧 LuaAPI 示例不适用于 SE 主线」这类划界语句（[S1] §来源优先级、[S8]）。
- **强度说明**：SE 手册**没有一句逐字说「SE 的 table 键可以是任意类型」**。这条属于「按原文否定式 + 原点版真源」推出的必然结果，落地前仍建议在真实 Editor VM 里跑一行 `local t = {}; t[{}] = 1; print(t[{}])` 验证。

---

## 4. 异：math 库

### 4.1 原点版 math 库是被重写的（[S12] §math库，原文）

> 「蛋仔的math库与标准Lua有显著差异,主要支持整数(integer)和定点数(Fixed)。」

| 项 | 原点版原文 |
|---|---|
| 数值模型 | 整数（integer）+ 定点数（Fixed） |
| 定点数范围 | `-2147483647.0 ~ 2147483647.0`，并注明「整数转定点数可能溢出」 |
| 常量 | `math.pi`、`math.e` |
| 类型转换 | `math.tointeger(var)`（向下取整）、`math.tofixed(var)` |
| 三角/反三角 | `math.sin/cos/tan`（弧度入）、`math.asin/acos/atan`（弧度出） |
| 对数/指数 | `math.log/log2/log10`、`math.exp/exp2` |
| 取整 | `math.round/ceil/floor/trunc` |
| 范围限制 | `math.clamp(x, min, max)` |
| 向量类型 | `math.Vector3(x:Fixed, y:Fixed, z:Fixed)`，带 `vec.x/y/z`、`vec:yaw`、`vec:pitch`、`vec:length()`、`vec:dot()`、`vec:cross()`、`vec:normalize()` 与 `+-*/` |
| 四元数类型 | `math.Quaternion(pitch,yaw,roll)` / `math.Quaternion(x,y,z,w)`，带 `rot:inverse()`、`rot:slerp(other,t)`、`rot.x/y/z/w`、`rot.yaw/pitch/roll` |

另有一条维护公告（同页末尾）：

> 「由于历史原因，在2025.10.30维护前的游戏版本中，Lua中math库默认欧拉角的旋转顺序为：pitch->yaw->roll（即XYZ顺序），而编辑器内显示的角度为roll->pitch->yaw（即ZXY顺序）。……将于2025.10.30维护后，将Lua中math库的默认欧拉角旋转顺序调整至与编辑器内一致。此次更改只影响维护后新创建的地图……」

### 4.2 SE 侧对应结论

| 维度 | 原点版 | SE（世界编辑器） | 依据 |
|---|---|---|---|
| math 库性质 | 重写实现（integer + Fixed） | **标准库入口**，不做原点版式定制 | [S1] 表末行 + 总述 |
| 定点数 `math.tofixed` | 有 | **未在 SE 手册中出现**（13 份页面 0 命中） | 检索 |
| `math.clamp` | 有 | **未在 SE 手册中出现**（0 命中） | 检索 |
| `math.Vector3` | 是官方向量类型 | **已废弃写法**；SE 用全局 `Vector3(...)` | [S1] §require 的规则 |
| `math.Quaternion` | 是官方旋转类型 | SE 用全局 `Quaternion(...)`（教程用 `Quaternion.FromEulerAngles`） | [S1][S3] |
| 欧拉序变更公告 | 有（影响旧地图） | **未见任何等价公告** | 检索 |

[S1] 的原始表述（§require 的规则，全章唯一直接谈 `math.Vector3` 的地方）：

> 「全局对象直接使用：`game`、`Enums`、`Vector3`、`Color`、`Quaternion`、`CFrame`、`RemoteEvent` 等都不需要 require。如果看到旧规则要求 `math.Vector3(...)`，以当前教程和运行时验证为准：正文统一使用全局 `Vector3(...)`。」

[S3] 补充了构造器双写法与弧度约定：

> 「可全局构造且支持直接调用的 Data 类型（包括常用内建 math 类型）通常支持两种等价写法：简写 `Vector3(1, 2, 3)` … 完整写法 `Vector3.New(1, 2, 3)`…」
> 「当前 Meta 中 `Quaternion.FromEulerAngles(...)` 和 `CFrame.FromEulerAnglesXYZ(...)` 都使用弧度。人更习惯用度数思考时，先用 `math.rad(90)` 转成弧度。」

### 4.3 SE 代码里实际用到的 math 成员（可反推白名单下限）

从 [S3][S4][S5][S14] 的正文代码块中实际出现：`math.ceil`、`math.floor`、`math.abs`、`math.max`、`math.huge`、`math.rad`、`math.random(a, b)`。

例：
- `print("[SE Lua Guide] 剩余时间:", math.ceil(remaining), "秒")` —— [S4] 最小示例
- `local z = cubeStartPos.z + math.random(-5, 5)` —— [S5]
- `if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then` —— [S14] capstone 配置校验片段

**`math.random` 可用**（教程主链实际使用）。但手册未声明其随机源、是否可设种子（`math.randomseed` 未出现）。

---

## 5. Lua 版本：未在手册中确认

**结论：手册任何一页都没有写 5.1 / 5.3 / 5.4 / LuaJIT。**

已检索范围（全文正则，非抽样）：

| 检索对象 | 关键词 | 结果 |
|---|---|---|
| 22 章教程 + release-status + README（[S1]–[S8]） | `Lua 5.x` / `lua5.x` / `LuaJIT` / `luajit` / `Lua 版本` | 0 |
| 同上 | `5\.[0-9]` | 仅命中无关数字（如「131 个 Lua 块」） |
| 原点版 [S12][S13] 及 `lua_advance`、`lua_debug` | 同上 | 0 |
| 全站 ToC（914 条「标题 → 链接」） | 「版本」「环境」「性能」 | 只有原点版的《性能评估》《Lua环境》，SE 侧无同类页 |

**线索（只能算线索，不能算结论）**：

1. `utf8` 被列为 SE 保留库 —— `utf8` 是 Lua 5.3 才进入标准库的；Lua 5.1 没有。若要保住这条推断，还得假设发行方自行移植了 `utf8`（引擎侧很常见，故不足以定版）。
2. `_VERSION` 在 SE 白名单第一行且「无」限制 —— 意味着**作者可以在运行时自己读出来**：`print(_VERSION)`。这是获取权威答案的最短路径。
3. SE 明确「不做原点版那样的 math 定制」，而原点版的 math 是 integer + **定点数(Fixed)**（32 位范围）。SE 若沿用该数值模型，`math.huge`、`math.abs(v) == math.huge` 这类写法会与定点数语义冲突；教程大量使用标准 Lua 语义（`math.huge`、NaN 自比较 `value ~= value`），**倾向于「SE 是接近标准语义的 Lua」**，但版本号仍未确认。

**建议的取证动作（未执行）**：在 SE 试玩中执行 `print(_VERSION)`、`print(math.type and math.type(1) or "no-math.type")`、`print(pcall(load))`，一次即可定版。

### 5.1 为什么这一项对本仓是硬风险，而不是好奇心

本仓（`spoke`，Lua 5.4 移植）的运行时**已经把 5.3+ 的语义写进代码**：

| 位置 | 依赖 | 最低版本 |
|---|---|---|
| `common/packages/spoke/runtime/packed_tree_coords.lua` | 位运算 `<<` 与按位或 | 5.3 |
| `common/packages/spoke/runtime/spoke_tree.lua:112` | `-math.maxinteger` | 5.3 |
| `common/packages/spoke/runtime/epoch_class.lua:26` | `table.unpack` | 5.2 |
| `tests/sanity_spec.lua` | `_VERSION == "Lua 5.4"`、`math.type` | 5.3（测试侧） |

已核对：运行时**没有**使用整数除法 `//`、`<const>`/`<close>`、`goto`、`string.pack`、`coroutine.close` —— 5.4 独有语法一处未用；`debug` 只出现在两处可选的栈快照，且都写成 `type(debug) == "table"` 守卫（`spoke_exception.lua:16`、`spoke_error.lua:13`），在移除 `debug` 的宿主里安全退化为 `nil`。**真正的最低门槛是 5.3**（位运算与 `math.maxinteger`）。

因此宿主若是 5.1 / 5.2 / LuaJIT（默认 5.1 语义），`require` 到这些文件是**语法错误或 nil 算术错误**，不是「行为差异」。而 `docs/eggy-host-integration-guide.md` 定下的接入方式正是「把库文件物理拷进 script 目录树」——任何入口一旦 `require("common.packages.spoke.api")`，这个前提立刻被验证或击穿。

**结论：`print(_VERSION)` 是 spoke 能否在宿主加载的前置条件，应先于任何接入动作执行。**

---

## 6. 标准库可用性速查（题面点名项）

| 符号 | 可用 | 原文/依据 | 备注 |
|---|---|---|---|
| `os` | ❌ 移除 | [S1]「以下标准库被移除」 | 无 `os.time`。要时间用 `World:GetServerTime()`（[S4]） |
| `io` | ❌ 移除 | [S1]、[S9] | 不能写文件；原点版开发者模式下「允许使用io库」（[S12]），SE 无此开关 |
| `debug` | ❌ 移除 | [S1] | 但**保留** `debug.traceback` 的等价物 `traceback()`（[S1] 白名单） |
| `package` | ❌ 移除 | [S1] | 无 `package.path`/`package.loaded`，因此模块系统是引擎自定义的 `require` |
| `load` / `loadstring` | **未在手册中确认** | 白名单未列；全站 0 命中 | 按「不在白名单即不可用」的保守读法：**视为不可用**，但手册没有显式否定句 |
| `require` | ✅ 保留（受限） | [S1]「仅限加载脚本工程目录下的其他 Lua 模块」 | 必须带目录前缀，不带 `.lua`，不能跨端 |
| `string.format` | **未逐成员确认** | [S1] 只说 `string` 保留、成员「以目标运行包为准」 | 教程正文用 `..` 拼接与 `print(a, b)` 多参，未出现 `string.format` |
| `math.random` | ✅ 使用中 | [S5] `math.random(-5, 5)` | 未声明种子/分布 |
| `coroutine` | ✅ 保留 | [S1]「协程标准库」 | 见 §7 |
| `pcall`/`xpcall`/`error`/`assert` | ✅ | [S1]「无」；[S6] 示例用 `pcall` 包 DataStore | — |
| `setmetatable` | ⚠️ 部分 | [S1]「不可使用 `__mode` 和 `__gc` 域」 | `__index` 等其它域按标准可用；弱表见 §15 |
| `getmetatable` | ⚠️ 仅 table | [S1]「仅可获取 table 的 metatable」 | 拿不到引擎对象（Unit/Data/Service）的 metatable |
| `traceback` | ✅ | [S1]「等价于 `debug.traceback`」 | 顶层全局，不在 `debug` 表里 |
| `utf8` | ✅ 保留入口 | [S1] | 教程正文未使用（0 命中） |
| `bit32` / 位运算 | **未在手册中确认** | 全站 0 命中 | 见 §8 |

---

## 7. coroutine 与调度

- **支持**：[S1] 白名单明确保留 `coroutine`，性质是「协程标准库」。
- **但手册引导不要直接用**：同一行紧接着「入门异步优先使用第 6 章的 Task 服务」；[S1] 又在表下补了一句「第 6 章则优先用 `Task:Spawn` / `Task:Wait` 讲协程，不要求新手直接操作 `coroutine`」。
- Task 服务（[S5] §Task 服务速查），全部经由 `game:GetService("Task")`：

| API | 说明 | 能否在主线程调用 |
|---|---|---|
| `Task:Delay(秒, fn)` | 延迟执行 | ✅ |
| `Task:Spawn(fn)` | 在新协程中执行 | ✅ |
| `Task:Wait(秒)` | 暂停当前协程 | ❌ 必须在协程中 |
| `Task:Defer(fn)` | 创建协程并放入调度队列，稍后恢复 | ✅ |

- [S5] 对协程语义的原话：「`Task:Spawn` 创建并立即恢复一个新的协程。协程可以理解为"一条可暂停、可恢复的执行线索"；它与其他任务协作调度，**不等于新建并行线程**。」
- 「公开 Task 文档要求在协程内调用 `Task:Wait`」—— 即 `Task:Wait` 在主线程抛错。
- 需要协程的 API 清单（[S5] §3.6）：`Task:Wait(n)`、`store:GetAsync(key, options)`、`store:UpdateAsync(key, fn)`；并警告「不同 Async API 不一定采用同一种完成方式……不能仅凭 Async 后缀猜调用方式」。
- `BindableEvent.Wait(duration)` 同样要求调用方「处在可挂起的协程中」（[S5] 开头）。

---

## 8. UTF-8 / 位运算 / 整型语义

| 问题 | 结论 | 依据 |
|---|---|---|
| UTF-8 支持 | `utf8` 库被列为 SE 保留入口 | [S1] 表末行 |
| 源码/字符串编码 | 未见编码声明；[S6] 提到「复杂代码优先写入临时 UTF-8 文件，再使用 `exec --file`」 | [S6] §试玩中执行临时代码 |
| 中文可用性 | 教程正文与示例日志直接写中文（`print("[SE Lua Guide] 这里是客户端 client")`） | [S1] |
| 整型/浮点子类型 | **未在手册中确认**；无 `math.type`、无整数除法 `//`、无位运算符出现在任何教程代码中 | 检索 0 命中 |
| 位运算（`&`/`|`/`~`/`<<`/`>>`，或 `bit32`） | **未在手册中确认**；SE 教程未使用，白名单也未列 `bit32` | 检索 0 命中 |
| 定点数（Fixed）语义 | **SE 侧不适用**（那是原点版 math 定制，SE 不做） | [S1] + [S12] |

> 工程建议（本笔记的判断，非手册结论）：在 SE 里不要依赖整数/浮点区分的细节（如 `t[1] == t[1.0]` 的键归一、`math.maxinteger`）。需要 64 位无符号比较时要先实测 `math.ult` 是否存在。

---

## 9. 模块加载机制：`require`

### 9.1 规则（[S1] §require 的规则，原文）

> 「`require` 必须带目录前缀，并且只能引用当前目录规则允许的模块。」
>
> - 双端都可用：`require("data.items")`、`require("common.remote_events")`
> - 只放客户端：`require("client.hud")`
> - 只放服务端：`require("server.round_manager")`

错误写法（[S1] 示例 1，原文注释保留）：

```lua
-- @runtime server
local Config = require("items")        -- 找不到 data/items.lua
local Hud = require("client.hud")      -- server 不能 require client
local Service = require("GameAPI")     -- game、Enums、Data 类型都是全局，不 require
```

[S9] 再从语言角度复述一遍：

> 「模块放在 `data`、`common`、`client` 或 `server` 中，引用路径包含目录前缀，例如 `require("data.round_config")`。**不要带 `.lua` 后缀**，也不要跨端引用 client/server 文件。」
> 「一个模块 `return Hud` 后，调用方拿到的是 table；如果它只定义 `Init`，还需要显式调用才能初始化。」

### 9.2 语义要点

| 要点 | 内容 | 依据 |
|---|---|---|
| 路径形式 | 点分模块名，**无 `.lua` 后缀**，第一段是目录名 | [S1][S9] |
| 作用域 | 仅脚本工程目录内 | [S1] |
| 跨端约束 | server 不能 require client，反之亦然；common 不可依赖 client/server | [S1] §目录职责 |
| 重复 require | 未声明是否缓存返回值；[S8] 只说「`data/*.lua` 也是 Lua 模块，首次 require 时执行并返回表」 | [S8] §代码块阅读约定 |
| 副作用 | 「不要在顶层获取 Service、绑定事件或启动逻辑」（针对 data/）；UI 模块「不要在 require 顶层自动绑定事件，应显式调用 `Init()`」 | [S1] §data 和 common 的区别 / §main.lua 应该做什么 |
| 不需要 require 的东西 | `game`、`Enums`、`Vector3`、`Color`、`Quaternion`、`CFrame`、`RemoteEvent` —— 全是**全局** | [S1] |

> 「`data/*.lua` 也是 Lua 模块，**首次 require 时执行并返回表**」—— 这是手册唯一提到「首次执行」的表述，暗示 `require` 有缓存，但**没有明说重复 require 是否复用**。标为未确认。

---

## 10. 目录边界（client / server / common / data）

原文表（[S1] §目录职责）：

| 目录 | 运行端 | 能引用谁 | 不能引用谁 | 典型内容 |
|---|---|---|---|---|
| `data/` | 双端可 require | 必要时引用其它纯 data 模块 | common/client/server | 纯配置、导出表、资源 URI |
| `common/` | 双端可 require | data | client/server | 工具函数、RemoteEvent 定义、常量 |
| `client/` | client | data/common/client | server | UI、输入、本地表现、相机 |
| `server/` | server | data/common/server | client | 计分、校验、存储、回合、跨服 |
| `official/` | 由官方生成 | 不建议引用或修改 | 不修改 | 官方脚本或辅助内容 |

生成方式（[S1] §从编辑器生成脚本工程）：

| 动作 | 生成或更新什么 | 用途 |
|---|---|---|
| 生成工程 | `client/`、`server/`、`common/` | 脚本入口和双端共享模块 |
| 导出数据 | `data/`，以及 `UINodes.lua`、`Prefab.lua` 等导出表 | UI 节点、预设、资源索引等编辑器数据 |
| 导出 API | `EggyAPI.lua` | 给 VS Code / Lua 语言服务使用的 API 提示与类型辅助 |

> 「`EggyAPI.lua` 不属于玩法代码，不要在业务脚本里 `require("EggyAPI")`。」—— [S1]

入口约定（[S1] §main.lua 应该做什么）：

> 「`client/main.lua` 和 `server/main.lua` **会自动执行**，但它们不应该越来越长。」
> 「`main.lua` 负责 require 模块…负责调用 `Init()` / `Start()`…玩法细节放进 Manager 或模块。」

---

## 11. 构建、加载与热重载

### 11.1 三处需要同步的内容

[S11] §工程、同步与试玩（原文）：

> 「地图文件、磁盘上的 Lua 工程、编辑器本次试玩所用的代码，是需要保持同步的三处内容。」

### 11.2 两条通路

1. **编辑器内**：「`LUA` → 蛋仔开发助手 → 生成工程 → 选本地路径 → VS Code 打开」，改完在开发助手里确认「同步完成」（[S1][S11]）。
2. **CLI（可复现路径）**，[S11] 原文流程：
   ```powershell
   & $tutorialCli editor-instances list --json
   & $tutorialCli --editor-instance $tutorialTarget code init --workspace $tutorialWorkspace --json
   & $tutorialCli code validate --workspace $tutorialWorkspace --strict --json
   & $tutorialCli --editor-instance $tutorialTarget code diff --workspace $tutorialWorkspace --json
   & $tutorialCli --editor-instance $tutorialTarget code push --workspace $tutorialWorkspace --dry-run --show-diff --json
   & $tutorialCli --editor-instance $tutorialTarget code push --workspace $tutorialWorkspace --json
   & $tutorialCli --editor-instance $tutorialTarget play start --wait-ready --json
   ```
   [S6] 另加了 `code diff` 的所有权检查：「发现 `only-local`、`only-map` 或 `differs` 时先确认所有权，不得机械 push / pull 覆盖他人改动」，以及 `code push` 返回的 `deletions_skipped` 需逐项确认（[S11]）。

### 11.3 编译还是解释？

- 手册**没有**说 SE 是编译执行还是解释执行。
- 可观察到的是：发布说明记录「**真实 Editor VM 编译**」流程 —— [S7]：「本系列 131 个正文 Lua 块通过真实 Editor VM 编译」；历史基线行：「全量真实 Editor VM 编译 | 131/131 compile_pass；本轮全部重新执行，无缓存复用」；「当时的 131 个代码块均能被真实 SE Lua VM **解析**」。
- 用词是「VM / 编译 / 解析」，**未提字节码、预编译、`luac`**。因此只能写：**存在一个「Editor VM」在加载时解析/编译脚本**，其形态未在手册中确认。

### 11.4 热重载

- 手册的做法是「**停下改、再跑**」，不是热重载：
  - [S11]：「要改代码时，先退出试玩，再保存、同步、重新试玩。」
  - [S10]：「本地文件保存成功**不等于**编辑器内存中的代码已经更新。停止试玩后再改代码，重新运行时只看这次会话的日志。」
- 因此：**会话内热重载未在手册中确认**；可以确认的是「必须同步 + 重新试玩才生效」，且旧日志不能代表新代码。

---

## 12. 双端模型与逻辑帧

### 12.1 统一世界

[S4] §统一世界（原文）：

> 「在世界版中，所有玩家连入同一个持续运转的世界。」
> - 「服务端（server）：权威状态。计分、倒计时、结算、存储、命中判定。」
> - 「客户端（client）：本地表现。UI 显示、输入响应、相机、音效。」
> - 「common：双端共享的常量、数据定义和纯工具函数；**不要在这里保存权威的可变状态**。」

### 12.2 逻辑帧率与时序

- **[S3]** §坐标系：「逻辑帧 30fps。」（原文一行）
- **[S4]** §逻辑帧时序：「SE 的逻辑帧**通常每秒约 30 次**，按以下顺序执行。**实际间隔可能波动**，因此需要按时间推进的逻辑应读取事件给出的 `deltaTime`，不要把"一帧"硬编码成固定秒数。」
  ```
  PreSimulation → 物理模拟 → PostSimulation → Heartbeat → FrameUpdate → PostFrameUpdate
  ```
- Heartbeat：「每帧触发一次，适合周期性检查」，且「不要在 Heartbeat 里创建对象、频繁查找或做复杂计算」（[S4] §常见错误）。
- 帧参数：“当前公开契约**只要求接收 deltaTime**。它表示本次逻辑帧的时间长度”（[S4] §Heartbeat 的参数）。
- 与这次讨论相关的一条注意：[S14]（第 22 章）用「`if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then`」做守卫 —— 说明运行时的数字可以出现 NaN/inf，与标准 Lua 语义一致（不是定点数）。

### 12.3 双端运行时差别（可确认项）

| 差别 | client | server | 依据 |
|---|---|---|---|
| 入口 | `client/main.lua` 自动执行 | `server/main.lua` 自动执行 | [S1] |
| 可 require 范围 | data/common/client | data/common/server | [S1] |
| 权威性 | 无（本地表现） | 权威（分数/结算/存储） | [S4] |
| 运行端判定 | `RunService:IsClient()` | `RunService:IsServer()` | [S1][S4] |
| 日志来源标记 | 「核对消息的 client/server 标记」 | 同 | [S11] |

> 「客户端和服务端**不是同一条顺序执行的脚本**」（[S1] §期望结果）—— 两端日志顺序不保证。

---

## 13. 报错、日志与栈追踪

### 13.1 输出通道

| 通道 | 说明 | 依据 |
|---|---|---|
| 编辑器输出窗口 | 首选手工通道，「打开试玩画面左上角的日志入口」 | [S11] |
| `log.txt` | 「**某些版本/导出流程**生成的试玩日志；实际位置以当前工具为准」 | [S1] §推荐工程结构 |
| `editor-cli status --json` 的 `log_file` | **权威路径**：「日志文件的实际路径由 `editor-cli status` 的 `log_file` 返回，**不要假定项目根目录一定有 log.txt**」 | [S6] |
| `LogService` | `LogService.MessageOut:Once(function(message, messageType) ... end)`；`LogService:Info(tag, table)` | [S6] |

### 13.2 日志规范（[S6]）

- 统一前缀（如 `[SE Lua Guide]`）；把模块与动作写进固定标签（`[Round] started`），便于精确检索。
- 成功路径与失败路径都要有日志。
- Heartbeat 里必须节流。
- 「不要记录预留服务器访问码、订单凭据、完整存档或其他敏感数据。」

### 13.3 栈追踪的表现形式

- **[S6] 明确提示要去日志里搜这些片段**（原文列出）：

  ```text
  attempt to
  stack traceback
  not found
  encoding is not valid
  [SE Lua Guide][WARN]
  ```

  → 说明运行时错误是 **Lua 经典消息风格**（`attempt to index a nil value` 一类），并且**带 `stack traceback` 段**。
- **[S6] §常见错误·只看最后一行报错**（原文）：「真正的错误源通常在 **stack trace 中间**。要看调用栈中**第一个指向自己脚本的文件和行号**。」
  → 栈里会出现脚本文件与行号，且引擎自身的帧在栈的两端。
- `traceback()` 全局可用，「等价于 `debug.traceback`」（[S1]），即可以自己抓栈字符串。
- `log trace --play-session ...` 是 CLI 的「语义错误提取」子命令；`log grep` 用来查 marker。「`log grep` 负责查期望 marker，`log trace` 负责提取语义错误；**不要只搜一两个英文错误片段就断言"没有错误"**」（[S6]）。
- 错误类型也包含资源侧：`encoding is not valid`（同上），说明文本/资源编码错误会以日志片段出现。

### 13.4 试玩中注入代码（调试手段）

```powershell
& $editorCli --editor-instance $editorTarget exec `
  "print('[SE Lua Guide][QA] probe=hello')" `
  --runtime server --json
```
（摘自 [S6] §试玩中执行临时代码，仅把实例变量名统一为 `$editorTarget`；原文即此三段式，`--runtime` 取 `server` 或 `client`。）

原文限制：「`exec --runtime server/client` 是**异步提交**；命令成功不等于片段后来执行成功。」「用唯一 marker 写入日志，再按本轮 `play_session` 回读；查到 BEGIN 而没有 END 也不能算通过。」「复杂代码优先写入临时 UTF-8 文件，再使用 `exec --file ...`」（[S6]）。

### 13.5 试玩状态机（判断"代码真的在跑"）

[S6] 要求停止后轮询 `status` 直到同时满足：

```text
edit_mode = true
in_game_runtime = false
editor_state = idle
```

---

## 14. 沙箱与限制：能确认的 / 不能确认的

### 14.1 能确认

| 限制 | 内容 | 依据 |
|---|---|---|
| 沙盒 | 脚本运行在「安全沙盒(SandBox)」，目的是「确保安全性和多人游戏状态一致性」 | [S12]（原点版原文）+ [S1]「同样运行在安全沙盒中」 |
| 库裁剪 | `io`/`os`/`package`/`debug` 移除 | [S1] |
| 全局白名单 | 「全局变量、函数和标准库按白名单管理」 | [S1] |
| 模块边界 | `require` 仅限工程目录 | [S1] |
| 端边界 | 不能跨端 require | [S1] |
| 元表 | `setmetatable` 禁 `__mode`/`__gc`；`getmetatable` 仅 table | [S1] |
| 持久化 | 不能靠文件/系统 API，必须走存储服务 | [S9][S1] |

### 14.2 **未在手册中确认**（重要：这些都查不到，不要臆造）

| 项 | 状态 |
|---|---|
| 单次脚本执行时限 / 超时中断 | 未在手册中确认。SE 系列全部页面检索「超时」「时限」仅命中玩法层（回合超时结算） |
| 内存上限 | 未在手册中确认 |
| 每帧 Lua 预算（ms/帧） | 未在手册中确认。（[S4] 只有性能建议：「不要在 Heartbeat 里做重活」） |
| 死循环保护 / 指令数上限 | 未在手册中确认 |
| 特性开关（feature flag） | 未在手册中确认。SE 侧唯一提到「开关」的是原点版的开发者模式（[S12]），而 SE 无此机制 |
| 协程数量上限 | 未在手册中确认 |
| `os.clock`/`os.time` 替代品 | 用 `World:GetServerTime()`（[S4]），但未说是墙钟还是逻辑时间 |

**结构性证据（说明"没有"是检索结果而非漏读）**：全站 ToC 的「性能」类条目只有 `/pc_md/lua/lua_profile`（原点版《性能评估》，讲 `debug.start_profile` 火焰图与内存分配栈）和手机版的两条——**SE 教程（`/se/lua/` 下 23 章 + 帮助页）没有任何性能评估 / 预算 / 限制专章**。而原点版的整套性能工具（`debug.start_memory_record`、`start_profile`、`end_profile`、`dump_profile_stacks`）**依赖 `debug` 库**，SE 又移除了 `debug`（现存的 `traceback` 是独立全局）—— 所以**在 SE 里没有等价的 profiler 入口**，这不是文档遗漏的可能性较低。

---

## 15. 已知冲突与风险（需运行时验证）

> **当前实测结论（2026-11）**：`docs/research/se-sandbox-probe-evidence.md`
> 已关闭本节的不确定性。编辑器试玩的服务端与客户端都接受 `__mode = "k"`
> 且强制回收后弱键消失；`__gc` 仍被 `setmetatable` 显式拒绝。下文保留手册原文、
> 历史推断与取证过程，不再作为当前运行时结论。

## 15.1 `setmetatable` 弱表：文档 vs 生产代码

- **文档**：[S1] 白名单 `setmetatable` 一行写明「不可使用 `__mode` 和 `__gc` 域」。
- **实例**：本机 `D:\dev\github\se-fish`（真实 SE 项目）在**生产代码**里用了弱表，`grep __mode` 共 10 处，例如：
  - `modifier_system/modifier_system.lua:43` `self._attachedModifiers = setmetatable({}, { __mode = "k" })`
  - `ability_system/ability_logic.lua:14` `local _attached = setmetatable({}, { __mode = "k" })`
  - `Mgr/MgrWeapon.lua:20`、`item_box/item_box_logic.lua:14`、`ability_system/api.lua:492` 等
- **冲突结论**：手册说 `__mode` 不可用，但生产代码大量依赖它，且**这些地图是能跑的**。手册没说「不可用」的具体后果。
- **两种可能，均需运行时验证**：
  1. 引擎**忽略** `__mode` → 弱表**退化为强表**：不报错，但**对象永不回收**，按 Unit/玩家为键做缓存的地方会内存只增不减（长会话地图很容易撞上）。
  2. 引擎**接受** `__mode`（即手册该行为过时/过度保守） → 行为正常。
- **对移植的影响**：任何以「弱表 = 自动清理」为前提设计的缓存（Spoke 的 Cleanup 索引、handle 表、订阅者表）都应假设最坏情况（强引用），用**显式 `Disconnect`/`Destroy`** 兜底，而不是靠 GC。

### 15.2 其它需要注意的文档不一致

| 现象 | 说明 | 依据 |
|---|---|---|
| 「你会学到什么」承诺了「表键」与「math 库」两小节，正文没有 | 只能靠一句总述 + 原点版文档反推 | [S1] |
| `math.Vector3(...)` 的旧写法 | 旧手册/旧规则用过，SE 现行是全局 `Vector3(...)` | [S1] |
| `data/` 与 `EggyAPI.lua` 默认不生成 | 要手动「导出数据 / 导出 API」 | [S1] |
| `log.txt` 是否存在 | 「某些版本/导出流程」才有，实际以 CLI `status` 的 `log_file` 为准 | [S1][S6] |
| 教程与 API 页面冲突时怎么办 | 「以目标版本的正式 API 页面和 Meta 为准，并停止复制冲突片段」 | [S8] |
| SE 页面的「来源优先级」 | Meta 契约 > 真实运行验证 > published/generated 文档 > 与当前 API 同版本的外部官方文档 > 旧手册 | [S1] §来源优先级 |

---

## 16. 对 spoke 移植的直接影响

> 以下是从上文事实推出的工程影响，属判断而非手册结论。

1. **无 `debug` / `os` / `io`** → 纯 Lua 版 Spoke 不能写 profiling、不能落盘 dump、不能 `os.clock` 计时。要时间只能 `World:GetServerTime()` 或用 `RunService.Heartbeat` 的 `deltaTime` 累加（[S4]）。
2. **逻辑帧 ≈30 fps 且会波动** → `Ticker` / `SpokeRuntime.FlushLayer` 的「每帧预算」必须以累计 `deltaTime` 决定「本帧是否该 Flush」，不能写死 `1/60`（[S3][S4]）。
3. **`setmetatable` 无 `__mode`（至少不可依赖）** → 上游用弱表维护的 handle/cleanup 索引必须换成显式注销，否则长会话泄漏（§15.1）。
4. **`pcall`/`xpcall`/`error`/`assert` 可用** → 可以保留上游的错误传播与「振荡守卫」式防御；但 `traceback` 在全局而非 `debug.traceback`（[S1]），诊断代码要写成 `local tb = traceback`。
5. **`require` 是自定义模块系统**，无 `package`/`package.loaded` → 不能靠 `package.loaded[x]=nil` 做模块热重载；也不能 `loadstring` 动态生成模块（`load` 未列入白名单）。
6. **表键可能支持任意类型（SE 不做原点版收缩）** → 上游以对象为键的字典（`Dictionary<Epoch, ...>`）可以直接映射成 Lua table；但**这一条只有推导，没有逐字确认**，移植时应写一个最小验证用例。
7. **`coroutine` 可用但手册推荐 Task 服务** → `Task:Spawn` 与 `coroutine.create` 都是「协作式、无线程」语义（[S5] 明说「不等于新建并行线程」），与 C# 版的单线程调度模型一致，可放心沿用；但 `Task:Wait` 必须在协程内，等于要求 Spoke 的「等待」路径始终跑在 `Task:Spawn` 里。
8. **双端两套入口、不能跨端 require** → Spoke 运行时若要有 client/server 共享代码，必须放 `common/`（[S1]），且不能在其中持有权威可变状态（[S4]）。
9. **日志即唯一可观测面**：没有 profiler，只有 `print` → 输出窗口 / `log_file`，以及 `LogService.MessageOut`（[S6]）。Spoke 若要暴露诊断，最好自建「结构化日志 + 统一前缀 + 节流」的小设施。

---

## 附录 A：检索记录（说明「未找到」是查过的）

| 检索词 | 范围 | 命中 |
|---|---|---|
| `Lua 5.x` / `lua5.x` / `LuaJIT` / `luajit` / `Lua 版本` | 22 章 + release-status + README + beginner 帮助页 + 原点版 lua_environment / lua_advance / lua_profile | 0 |
| `5\.[0-9]` | 同上（*.txt 全量） | 0（仅无关数字） |
| `dict(` | SE 全部 13 份页面 | 0（原点版 [S12] 有） |
| `开发者模式` | SE 全部页面 | 0（原点版 [S12] 有） |
| `LuaAPI` | SE 全部页面 | 2（都是「旧 LuaAPI 不适用」的划界句） |
| `tofixed` / `tointeger` / `math.clamp` | SE 全部页面 | 0（原点版 [S12] 均有） |
| `math.type` / `bit32` / `goto` / `::label::` | SE 全部页面 | 0 |
| `weak` / `__mode` | 手册 | 仅 [S1] 的「不可使用 `__mode` 和 `__gc` 域」 |
| `沙盒` / `超时` / `内存` / `预算` / `执行时限` / `循环保护` / `特性开关` | SE 全部页面 | 仅 [S12]（原点版沙盒描述）与玩法层的「超时结算」 |
| `性能` 类页面（ToC） | 全站 914 条 ToC | 只有 `/pc_md/lua/lua_profile`、`/mobile/performance/*`；`/se/lua/` 下无 |

## 附录 B：抓取与解析脚本

```python
# extract.py（正文在 <main> 之后；表格按 <tr>/<td> 还原为 " | " 分隔）
import re, html, sys
src, dst = sys.argv[1], sys.argv[2]
s = open(src, encoding='utf-8').read()
i, j = s.find('<main'), s.find('</main>')
seg = s[i:j] if (i >= 0 and j > i) else s
seg = re.sub(r'<(script|style)[^>]*>.*?</\1>', ' ', seg, flags=re.S)
# 实际实现另把每个 <table> 单独渲染为 <<<TABLE>>> … <<<END TABLE>>> 区块，
# 行内单元格以 ' | ' 连接，避免表头与表体被压成一行（否则 13 行白名单会糊成一串）。
```

用法（Windows python 看不到 `/tmp`，先 `cygpath -w`）：

```powershell
curl -sSL --max-time 60 "https://u5-creator.s3.game.163.com/manual/se/lua/01-project-setup-and-entrypoints.html" -o C:\Temp\u5\ch01.html
& "C:\Users\<you>\AppData\Local\dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe" extract.py C:\Temp\u5\ch01.html C:\Temp\u5\ch01.txt
```
