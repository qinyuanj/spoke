# 蛋仔 SE 宿主能力盘点：帧节拍、时间源、日志、等待原语

**调研目标**：为一期「把 spoke 升级到 SE（蛋仔世界编辑器）宿主环境」的能力盘点取证。回答四个具体问题——(1) 每帧节拍入口 `RunService.Heartbeat`，(2) 时间源 `World:GetServerTime()`，(3) 日志 `print` / `LogService` / `editor-cli log grep`，(4) 等待原语 `Task`——并在最后逐项裁决 spoke 到底需不需要。

**调研日期**：2026-11-19（Asia/Shanghai）
**一手来源**：《工坊手册》，站点根 `https://u5-creator.s3.game.163.com/manual/`，分两类页面：**教程章**（`/manual/se/lua/`）与 **Editor API 页**（`/manual/se/game_api/`、`/manual/se/editor_api/`）。
**抓取方式**：`curl` 取整页 HTML，再用正则剥标签（表格按 `tr/td` 还原为 ` | ` 分隔）。教程页 HTML 300–490 KB，前 100 KB 全是侧边栏，`web_fetch` 在 100000 字符处截断拿不到正文，故全程未使用。

> **与 `docs/research/eggy-u5-lua-runtime.md` 的关系**：上一轮已确证沙盒与白名单（移除 `io`/`os`/`package`/`debug`、保留 `coroutine`/`traceback`/`print`）、逻辑帧约 30fps 会波动、`editor-cli` 日志闭环、以及「表键 / math 库 / Lua 版本未确认」三处空白。**本文不重复这些**，只做两件上一轮没做的事：① 把 **Editor API 页**（每个 Service / Unit / Data 类型的逐成员签名页）纳入取证，拿到可引用的**函数签名与参数类型**；② 把「SE 有哪些能力」翻译成「spoke 需要哪几项」的裁决。

---

## 0. 来源清单

| 代号 | URL | 页面类型 / 内容 |
|---|---|---|
| **[C1]** | <https://u5-creator.s3.game.163.com/manual/se/lua/01-project-setup-and-entrypoints.html> | 教程第 1 章：白名单、`require`、来源优先级 |
| **[C3]** | <https://u5-creator.s3.game.163.com/manual/se/lua/03-world-client-server-loop.html> | 教程第 3 章：**逻辑帧时序、Heartbeat 用法与参数、GetServerTime 倒计时** |
| **[C4]** | <https://u5-creator.s3.game.163.com/manual/se/lua/04-game-and-services.html> | 教程第 4 章：**`game` 全局、`GetService`、Realm、常用服务快查表、API 查阅规则** |
| **[C5]** | <https://u5-creator.s3.game.163.com/manual/se/lua/05-world-unit-scene-tree.html> | 教程第 5 章：**World 根、Unit 继承树、FindFirstChild / CreateUnit / Destroy** |
| **[C6]** | <https://u5-creator.s3.game.163.com/manual/se/lua/06-events-task-timer.html> | 教程第 6 章：**事件（Signal / BindableEvent）、TimerService、Task 四件套与协程** |
| **[C21]** | <https://u5-creator.s3.game.163.com/manual/se/lua/21-testing-debugging-qa.html> | 教程第 21 章：**日志规范、editor-cli log grep / log trace、LogService 示例** |
| **[C22]** | <https://u5-creator.s3.game.163.com/manual/se/lua/22-capstone-projects.html> | 教程第 22 章：六文件工程（Heartbeat 驱动 HUD / 回合的真实用法） |
| **[A-RS]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/service/RunService.html> | **API 页**：RunService（5 事件 / 4 函数） |
| **[A-W]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/service/World.html> | **API 页**：World（`GetServerTime` 签名） |
| **[A-T]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/service/Task.html> | **API 页**：Task（Spawn / Defer / Cancel / Delay / Wait） |
| **[A-TS]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/service/TimerService.html> | **API 页**：TimerService（`CreateTimer`） |
| **[A-LS]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/service/LogService.html> | **API 页**：LogService（1 事件 / 7 函数） |
| **[A-MT]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/enum/MessageType.html> | **API 页**：`Enums.MessageType` 四个枚举值 |
| **[A-SIG]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/data/Signal.html> | **API 页**：Signal（`New` / `Connect` / `Once` / `Fire`，**无 Wait**） |
| **[A-BE]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/unit/BindableEvent.html> | **API 页**：BindableEvent（`Wait(duration?)` 返回值语义） |
| **[A-CONN]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/data/Connection.html> | **API 页**：Connection（`Disconnect()`） |
| **[A-U]** | <https://u5-creator.s3.game.163.com/manual/se/game_api/unit/Unit.html> | **API 页**：Unit（6 生命周期事件签名） |
| **[TOC]** | <https://u5-creator.s3.game.163.com/manual/>（全站侧边栏映射） | 类型名 → API 页 URL 的全量索引（例如 `LogService -> /se/game_api/service/LogService`），本文所有 API 页 URL 由此索引取得 |

### 0.1 API 页在手册体系里的地位（这决定了本文的取证强度）

手册自己给了来源优先级 —— **[C1] §来源优先级**：

> 「本系列会参考 Meta 契约、.codemaker 规则、published API 文档和真实运行验证。遇到冲突时按下面顺序处理：
> 1. **当前 Meta 契约**：`se-lua/sdk/meta/`、`meta_reference.txt` 和 meta-spec 派生规则。
> 2. **真实运行验证结果**，用于验证行为，不新增未进 Meta 的作者 API。
> 3. **published/generated 文档**、.codemaker 中仍然有效的工程规则。
> 4. 与当前 API 体系和版本一致的外部正式官方文档……
> 5. 旧手册或旧规则中的历史写法。」

`/se/game_api/*` 这类页面在页头标注 `Kind / Realm / 继承关系`，并有 `签名：` 行，属于上面第 3 档「published/generated 文档」。**本文把它当「一等原文」引用签名，但在涉及语义细节（时基、单调性、调度粒度）时明确降级为「未确认」**，因为手册没有任何一处承诺这些。

配套的边界规则（同样重要，属于「能力盘点」的一部分）—— **[C4] §常用服务速查** 表下：

> 「这张表不是完整 API，只是学习路线图。具体函数、属性、事件和 Realm 以当前公开 API 页面为准；页面没有公开的成员，一律当作当前不可用。」

> 「如果一个能力没有出现在当前公开 API 中，就把它视为尚未开放，不用内部名字或历史写法绕过限制。」—— [C4] §API 查阅顺序

即：**本笔记的取证边界 = 公开 API 页上列出的成员**。页面没写的能力（例如 `RunService:BindToRenderStep`、`os.clock` 替代品的精度承诺）一律记为「未在手册中确认」，不写成「不存在」。

### 0.2 本文的记号约定

- **原文** = 手册逐字（或近乎逐字，仅去掉 HTML 排版空白）的引用，给出 `[代号] §小节标题`。
- **推导** = 我基于原文的判断，必须能一句一句回指到上面的原文。
- **未在手册中确认** = 检索过、确实没有；不是「没查」。
- **[S1] / [S5] / [S7] / [S11]** = 沿用上一轮笔记 `docs/research/eggy-u5-lua-runtime.md` 的来源代号（不改号，便于两文互查）。

---

## 1. 结论速览

| 问题 | 结论 | 依据强度 |
|---|---|---|
| 每帧一次的回调入口 | **`RunService.Heartbeat:Connect(fn)`，回调收一个 `deltaTime: Float`（秒）** | 原文（[C3] §逻辑帧时序 / §Heartbeat 的参数；[A-RS] §事件 → Heartbeat） |
| 有没有别的「每帧一次」官方入口 | **没有**。手册只把 Heartbeat 称作「每帧触发一次」，其余 4 个帧事件（`PreSimulation`/`PostSimulation`/`FrameUpdate`/`PostFrameUpdate`）是**帧内阶段**，不是替代入口 | 原文 + 推导；替代入口「未在手册中确认」 |
| 帧率 | **约 30 fps，实际间隔会波动，必须按 `deltaTime` 推进** | 原文（[C3] §逻辑帧时序） |
| Heartbeat 双端可用 | **是**，「客户端与服务端均可监听（用户验证确认）」；**事件在订阅的端本地触发，跨端不同步** | 原文（[A-RS] §注意事项） |
| 时间源 | **`World:GetServerTime() -> Float`（秒）**，Realm `common`，双端可读 | 原文（[A-W] §函数 → GetServerTime；[C4] §常用服务速查） |
| 时间源的时基 / 单调性 | **未在手册中确认**（没说是 epoch、服务端起算还是逻辑帧累计；没有「单调」字样） | 检索；见 §3.3 |
| 日志出口 | `print`（白名单无限制）+ `LogService`（1 事件 7 函数）+ 编辑器输出窗口 + 本轮 `log_file` | 原文（[C1] 白名单表；[A-LS]；[C21] §日志规范） |
| `log grep` 能取到什么 | **本轮 `play_session` 的日志文件**，按 marker 正则检索；`log trace` 另做语义错误提取；可加 `--platform server` | 原文（[C21] §4. 试玩中按 session 查日志和截图） |
| `print` 与 `LogService` 的关系 | `print` 显然进本轮日志（`exec` 里 `print` 后能 `log grep` 出来）；**`print` 是否也触发 `MessageOut` 未逐字确认**，但 [C21] 的「递归日志风暴」警告强烈暗示是 | 原文 + 推导，见 §4.4 |
| 等待原语 | `Task:Spawn/Defer/Delay/Cancel/Wait`；**`Task:Wait` 只能在协程内调用**，主线程调用报错 | 原文（[C6] §3.4 / §3.7；[A-T] §注意事项） |
| `Task:Defer` 的语义 | 「创建一个任务协程并将其放入调度队列，**在当前帧结束后执行**」 | 原文（[A-T] §函数 → Defer） |
| 同帧多事件的顺序 | **不要假设「先注册的回调先执行」** | 原文（[C6] §不要依赖同一帧内多个事件的先后顺序） |
| `Signal` 能 `Wait` 吗 | **不能**：「Signal 没有 `Wait()`」 | 原文（[C6] §事件系统核心 API） |
| 周期性定时器 | `TimerService:CreateTimer(repeatCount, interval, execute, func)`；**「定时触发仍受调度影响，不保证毫秒级准点」** | 原文（[C6] §Timer 参数说明；[A-TS]） |

---

## 2. 帧节拍：`RunService.Heartbeat`

### 2.1 帧内顺序（原文，一张图定性所有帧事件）

**[C3] §逻辑帧时序**：

> 「SE 的逻辑帧**通常每秒约 30 次**，按以下顺序执行。**实际间隔可能波动**，因此需要按时间推进的逻辑应读取事件给出的 `deltaTime`，不要把"一帧"硬编码成固定秒数。」

```
PreSimulation → 物理模拟 → PostSimulation → Heartbeat → FrameUpdate → PostFrameUpdate
```

> 「最常用的是 Heartbeat，每帧触发一次，适合周期性检查。」—— [C3] §逻辑帧时序

这三句合起来就是「官方推荐的每帧一次入口」的答案：**Heartbeat**，且它是这六个阶段里唯一被单独点名为「最常用」的。`FrameUpdate` 被描述为「与渲染同步的每帧逻辑」（[A-RS]），`PostFrameUpdate` 是「帧末清理」（[A-RS]）——它们不是「另一些每帧入口」，只是同一帧的不同阶段。

### 2.2 五个帧事件（[A-RS] §事件，签名原文）

| 事件 | 签名 | 触发域 | 原文说明 |
|---|---|---|---|
| `PreSimulation` | `PreSimulation(deltaTimeSim: Float)` | `local` | 「每帧在物理模拟前触发，用于在物理计算前设置力或速度等。」 |
| `PostSimulation` | `PostSimulation(deltaTimeSim: Float)` | `local` | 「每帧在物理模拟完成后触发，用于处理物理模拟后的逻辑。」 |
| **`Heartbeat`** | **`Heartbeat(deltaTime: Float)`** | **`local`** | **「每帧逻辑帧更新时触发，提供 deltaTime 参数。」** |
| `FrameUpdate` | `FrameUpdate(deltaTime: Float)` | `local` | 「每帧逻辑帧更新时触发，用于执行与渲染同步的每帧逻辑。」 |
| `PostFrameUpdate` | `PostFrameUpdate(deltaTime: Float)` | `local` | 「每帧逻辑帧更新完成后触发，适合执行帧末清理或延迟操作。」 |

三处注意（都是原文）：

1. **参数表要把 `deltaTime` 和 `deltaTimeSim` 分开**：只有 `PreSimulation` / `PostSimulation` 是 `deltaTimeSim`（「物理步长」），Heartbeat / FrameUpdate / PostFrameUpdate 是 `deltaTime`（「逻辑帧时间长」）。**两者不是同一个量**，物理步长可能被固定或子步进，逻辑帧间隔才是 30fps 那个数。
2. **触发域是 `local`**：「事件在订阅的端本地触发，跨端不会自动同步。」（[A-RS] §注意事项）
3. **「用户验证确认」这个词**：[A-RS] §注意事项 原文「Heartbeat 事件当前在客户端与服务端均可监听（用户验证确认）」——手册自己标注这条不是 Meta 契约而是运行验证结论，属第 2 档证据。

### 2.3 `Connect` / `Once` / `Disconnect`

- **`Connect(func) -> Connection`**：[A-RS] §使用要点 原文「使用 `RunService.Heartbeat:Connect(function(deltaTime) ... end)` 注册每帧回调，`deltaTime` 为自上一帧以来的时间间隔（秒）。」
- **`Once(func) -> Connection`**：[A-RS] §事件 → Heartbeat 的示例代码就是 `RunService.Heartbeat:Once(function(deltaTime) ... end)`；[C3] §Heartbeat 的参数 的同名示例也是 `Once`。`Once` 的语义与 `Signal.Once` 一致：「当信号第一次被触发时该函数会被调用，之后自动断开连接。」（[A-SIG] §函数 → Once）
- **`Disconnect() -> void`**：[A-CONN] §函数 → Disconnect 原文「断开当前连接，停止接收该连接所监听的事件。」[A-RS] 的「监听 Heartbeat 并在首帧后断开」示例就是在回调内 `connection:Disconnect()`：

```lua
-- @runtime client
local RunService = game:GetService("RunService")
local connection = nil
connection = RunService.Heartbeat:Connect(function(deltaTime)
  print(string.format("Heartbeat: deltaTime=%.4f", deltaTime))
  if connection ~= nil then
    connection:Disconnect()
    connection = nil
  end
end)
```

（摘自 [A-RS] §代码示例，原文如此，`string.format` 也在其中实际使用。）

- **`Connection` 的归属**：[A-CONN] 原文「Connection 是事件订阅的句柄……它由 `Signal:Connect()` 返回，不可直接构造。」—— 即 `RunService.Heartbeat` 本身是 **Signal 类型的事件属性**，所以下一条很重要：

> **`Heartbeat:Wait()` 不存在。** [C6] §事件系统核心 API 原文：「Signal 没有 `Wait()`，不要从其他 Lua 引擎照搬 `signal:Wait()`。」既然 Heartbeat 是 Signal（`Connect` 返回 Connection 且无 Unit 级 `Wait` 成员），**在 SE 里无法「等待一帧」，只能 `Connect` 一个回调**。这是推导，但两段原文各自都很硬（Signal 无 Wait + Connection 由 Signal:Connect 返回）。

### 2.4 `deltaTime` 的契约强度：只承诺「时长」，不承诺别的

**[C3] §Heartbeat 的参数** 原文：

> 「当前公开契约**只要求接收 deltaTime**。它表示本次逻辑帧的时间长度，可用于按时间更新玩法状态。」

「只要求接收」= 官方只承诺这一个入参，**不承诺**回调的其它位置参数、不承诺一帧内调用几次、不承诺间隔下限/上限。这些都是「未在手册中确认」（见 §8）。

[A-RS] §注意事项 又重复了一次单位：「服务端可用于驱动每帧逻辑（deltaTime 单位为秒）」。

### 2.5 官方明确反对的两种 Heartbeat 用法（原文）

**[C3] §常见错误**：

> 「错误：Heartbeat 里每帧打印 —— Heartbeat 每秒触发约 30 次，如果不节流，日志会被刷屏。用 `nextLogTime` 控制打印频率。」
>
> 「错误：Heartbeat 里做重活 —— 不要在 Heartbeat 里创建对象、频繁查找或做复杂计算。它适合轻量级的状态检查。」

**[C21] §日志规范** 把它写成了一条规范：「Heartbeat 中必须节流，不能每帧刷屏。」

这两条对本仓是直接的预算约束：**Heartbeat 回调里只应做「把 pending 的树推进一步」这种 O(1) 调度动作，不应做场景查找或日志输出**。

### 2.6 同帧多事件不保证顺序（这条决定了 Auto/Manual 的边界）

**[C6] §不要依赖同一帧内多个事件的先后顺序** 原文：

> 「同一个逻辑帧里可能触发多个单位事件。**不要假设"先注册的回调一定先执行"**，也不要让两个回调通过隐含顺序共同修改同一份关键状态。更稳妥的做法是：**回调只收集本帧发生的事实，再由一个统一的结算函数在明确阶段处理**；如果必须错开处理，使用当前公开的 `Task:Delay` 或下一帧调度方式，并再次检查对象是否仍然有效。」

> 「这条规则不会改变 `Connect` 的写法，但会影响你的业务设计。」

**推导**：这正好是 ADR 0002 / 0004 的「Auto 树 = 回调内同步排空」的宿主版证据 —— 能保证的只有**同一个回调内部**的顺序（同步 Lua 天然保证），**回调与回调之间**的顺序手册明确说不要依赖。所以：

- Auto 树（同步 inline flush）与这条规则**不冲突**：它保证的范围恰好只到「回调返回前」。
- Manual 树如果在「两个同帧事件之间」指望 flush 时机，就**违反**了这条规则。

---

## 3. 时间源：`World:GetServerTime()`

### 3.1 签名（原文）

**[A-W] §函数 → GetServerTime**：

> 「签名：`GetServerTime() -> Float` (服务器时间，单位为秒)
> 获取当前服务器时间，单位为秒。」

**[A-W] §概述**：

> 「World 是三维世界的根容器……它提供 `CreateUnit` 按类型动态创建单位、`CreateAsset` 依据资产标识批量生成单位，以及 **`GetServerTime` 获取统一服务器时间**……」

**Realm**：[A-W] §概览 表 —— `Kind: Service`、`Realm: common`。

### 3.2 双端都可读（原文）

**[C4] §常用服务速查** 表里 World 那一行：

> 「World | common | server 创建/销毁场景 Unit；**双端可读服务器时间**」

第 4 章的两个示例直接把两端都打印出来：

```lua
-- server/main.lua（[C4] 示例 2）
print("[SE Lua Guide] ServerTime:", World:GetServerTime())

-- client/main.lua（[C4] 示例 3）
print("[SE Lua Guide] SyncedTime:", World:GetServerTime())
```

注意客户端那行的标签是 **`SyncedTime`**（同步时间），不是 `ServerTime` —— 手册用两个词标注同一个函数在两个端的语义。

### 3.3 时基与单调性：**未在手册中确认**

检索范围与结果：

| 检索词 | 范围 | 结果 |
|---|---|---|
| `单调` | 全部 SE 教程页 + 全部已抓 API 页 | 0 命中 |
| `时基` / `时间戳` / `回退` / `跳变` | 同上 | 0 命中（`回退` 仅命中第 22 章 HUD 的「旧快照不使 HUD 回退」，与时间无关） |
| `epoch` / `Unix` / `1970` / `服务器启动` | 同上 | 0 命中 |

因此：

- **返回值是「秒」**（原文，[A-W]）。
- **是「统一服务器时间」**（原文，[A-W] §概述）——「统一」二字是全站唯一暗示「跨端同基准」的词。
- **起点、精度、是否单调、长期运行是否会回绕/回退，全部未在手册中确认**。

### 3.4 双端是否同源：**原文没有一句直说，但手册自己的示例依赖它成立**

真正能当证据的是代码用法，而不是描述：

1. **[C3] §客户端如何显示服务端倒计时**（原文）：「服务端保存权威的回合状态，并把"状态快照"发给已准备好的客户端。**快照至少包含当前阶段和结束时间。** 客户端缓存快照，**用自己的 Heartbeat 刷新显示**」。
2. **[C22] 的 HUD 实现**（原文代码）：服务端把 `serverTime = World:GetServerTime()` 和 `endTime` 一起下发，客户端算：

```lua
local now = World:GetServerTime()
if now < nextUpdateTime then return end
nextUpdateTime = now + 1
labelTime.Text = "倒计时：" .. math.max(0, math.ceil(roundEndTime - now))
```

`roundEndTime` 来自**服务端**，`now` 取自**客户端**，两者直接相减还取了 `math.max(0, ...)` 兜底。

3. **[C21] 的 testspec 模板**（原文）：「收到 `HudSnapshot { phase, endTime, serverTime, score }` 后，`label_time` 按 **server 时间基准**刷新。」

**推导**：这三处构成一条一致的隐含契约 —— **`World:GetServerTime()` 在 client 与 server 返回同一时间基准上的秒数**，否则第 3 章和第 22 章的整套倒计时示例都不成立。但请注意强度：**手册没有一句逐字写「两端数值同基准」**，且第 22 章代码只通过了「真实 Editor VM 编译」（上一轮 [S7] 结论），不是显示正确的运行证明。落地前建议在一次试玩里同时打印两端 `GetServerTime()` 对比 —— 这是 5 行代码能做的事。

### 3.5 `GetServerTime` 与 `deltaTime` 的关系：手册没说

**[C3] 的倒计时示例**把两者混着用：Heartbeat 驱动节拍、`World:GetServerTime()` 读当前时间、`deltaTime` 收下但没用。**手册从未说明 `GetServerTime()` 的推进是否与 `deltaTime` 累加一致**，也没说两者是否会在同一帧内不同步。标为未确认（§8）。

### 3.6 为什么这一项对 spoke 是「候选而非必需」

`os` 库在 SE 被移除（上一轮 [S1] 结论），所以 **`World:GetServerTime()` 是 SE 里唯一的墙钟候选** —— 这点成立。但 spoke 现在**根本不用墙钟**：

- `SpokeRuntime._clock`（`common/packages/spoke/runtime/spoke_runtime.lua:14`）初值 `0`，`next_timestamp()`（同文件 37–41 行）每次 `+1` 返回，用途是**Auto 树排序的单调序号**（spec §3.7「ordered by lower flush layer first, then by monotonically increasing spawn timestamp」）。
- `runtime_frames.lua:19-20` 用的是同一个 `_clock` 作为**帧版本号**。
- 全 `common/` 检索 `os.clock` / `os.time` / `game:GetService` / `RunService` / `EVENT.` —— **0 命中**。

即：**spoke 的「时钟」是计数器，不是时间**。它需要的是「严格单调、可比较、无精度问题」的序号，而 `GetServerTime()` 给的是浮点秒（精度、单调性都未确认）。**用浮点墙钟替换整数序号会是一次纯粹的风险增加**，见 §7。

---

## 4. 日志：`print` / `LogService` / `editor-cli`

### 4.1 `print`：白名单在册，且是教程的默认日志手段

**[C1] 白名单表**（原文行）：`print` | 限制「无」。

**[C21] §日志规范** 给出的全部日志函数示例都只用 `print`：

```lua
-- @runtime server
local function LogRoundStarted(gameEndTime)
  if type(gameEndTime) ~= "number" then
    print("[SE Lua Guide][WARN] 回合结束时间无效")
    return
  end
  print("[SE Lua Guide][Round] started endTime=", gameEndTime)
end
```

配套规范（原文）：

> - 「使用统一前缀，例如 `[SE Lua Guide]`。」
> - 「把模块和动作写进固定标签，例如 `[Round] started`，方便精确检索；不要只靠自然语言句子。」
> - 「成功路径和失败路径都要有日志。」
> - 「Heartbeat 中必须节流，不能每帧刷屏。」
> - 「临时诊断日志解决问题后要删除，保留关键业务日志。」
> - 「不要记录预留服务器访问码、订单凭据、完整存档或其他敏感数据。」

输出到哪：[C1] §期望结果 原文「运行游戏后，**在编辑器输出窗口**中应该看到类似日志。部分版本或导出流程也会生成 `log.txt`；没有这个文件不代表脚本没运行，应以当前编辑器输出和工具实际提供的日志入口为准。」

### 4.2 `LogService` 全量成员（签名原文，[A-LS]）

`Kind: Service` · `Realm: common` · 引用数：「7 函数 / 1 事件」。

**事件（1）**

| 事件 | 签名 | 触发域 | 原文 |
|---|---|---|---|
| `MessageOut` | `MessageOut(message: String, messageType: MessageType)` | `local` | 「当 LogService **输出任意日志消息**时触发，携带消息内容和消息类型。」 |

**函数（7）**

| 函数 | 签名 | 说明（原文摘要） |
|---|---|---|
| `Output` | `Output(message: String, context?: Map) -> void` | 「输出一条**普通输出级别**的日志消息，可附带可选的上下文信息。」 |
| `Info` | `Info(message: String, context?: Map) -> void` | 「输出一条**信息级别**的日志消息，可附带可选的上下文信息。」 |
| `Warn` | `Warn(message: String, context?: Map) -> void` | 「输出一条**警告级别**的日志消息，可附带可选的上下文信息。」 |
| `Error` | `Error(message: String, context?: Map) -> void` | 「输出一条**错误级别**的日志消息，可附带可选的上下文信息。」 |
| `Log` | `Log(messageType: MessageType, message: String, context?: Map) -> void` | 「输出一条指定类型的日志消息……」（`messageType` 是**第一个**参数） |
| `GetLogHistory` | `GetLogHistory() -> Array<LogRecord>` | 「每条记录包含 `Message`、`MessageType`、`Timestamp` 与可选的 `Context` 字段；**字段名称大小写敏感**。」 |
| `ClearOutput` | `ClearOutput() -> void` | 「清除 LogService 中所有已输出的日志历史记录。」 |

**注意签名修正**：上一轮笔记（`eggy-u5-lua-runtime.md` §13.1）把第三项记成 `LogService:Info(tag, table)`。按 [A-LS] 的逐成员页，真实签名是 **`Info(message: String, context?: Map)`**，第一个参数**是消息文本**，`context` 是可选的结构化附加表。第 21 章的示例 `LogService:Info("qa_probe", { module = "tutorial" })` 与此一致（`"qa_probe"` 是消息，`{module=...}` 是 context）。

注意 `Log` 的参数顺序与其它四个**不同**：`Log(messageType, message, context?)` 而 `Info(message, context?)`。

### 4.3 `Enums.MessageType`（[A-MT] §枚举值，原文表）

| 值 | 名称 |
|---|---|
| 0 | `MessageOutput` |
| 1 | `MessageInfo` |
| 2 | `MessageWarning` |
| 3 | `MessageError` |

引用方式（[A-MT] §使用要点）：`Enums.MessageType.MessageOutput` 这种形式；「枚举值必须通过 `Enums.MessageType` 命名空间访问，**禁止使用数字代替**。」

`MessageOut` 的第二个参数就是这个类型（[A-MT] §适用场景：「在订阅 `LogService.MessageOut` 事件时根据回调参数中的 `messageType` 进行分支处理」）。

### 4.4 `print` 与 `LogService` 是什么关系

能当原文用的只有这两条：

1. **`print` 的输出一定进本轮日志文件**（否则下面这条 [C21] 的跑测闭环不成立）：

```powershell
& $editorCli --editor-instance $editorTarget exec `
  "print('[SE Lua Guide][QA] probe=hello')" `
  --runtime server --json
& $editorCli --editor-instance $editorTarget log grep `
  "\[SE Lua Guide\]\[QA\] probe=hello" `
  --log-path $playLog --play-session $playSession --platform server --json
```

（摘自 [C21] §试玩中执行临时代码，原文如此。）—— **`print` 写进的东西，`log grep` 能按 marker 搜到**。这是「print → log_file」的**直接**证据。

2. **`print` 很可能也触发 `MessageOut`**（推导，但有强依据）：

> 「这里必须用 `Once`：如果用永久 `Connect`，又在回调里继续 `print`，新日志可能再次触发同一个回调，形成**递归日志风暴**。」—— [C21] §LogService

如果 `print` 不产生日志消息，这句话就没有意义。所以**推导**：`print` 产出的消息会经过与 `LogService:Output/Info/...` 相同的出口，`MessageOut` 两边都能收到。

**仍未在手册中确认**：`LogService:Info`/`Warn` 的输出是否也落进 `log_file`（只证实了 `print` ➜ `log_file` 与 `LogService 输出` ➜ `MessageOut` 两条边，第三条边 `LogService 输出` ➜ `log_file` 没有直接证据，虽然几乎肯定是通的）。

### 4.5 `editor-cli` 的日志通道（第 21 章，原文）

**第 1 层：日志文件在哪** —— [C21] §日志文件（原文）：

> 「日志文件的实际路径由 `editor-cli status` 的 `log_file` 返回，**不要假定项目根目录一定有 `log.txt`**。日志可以在试玩中按 session 查询；停止试玩的意义是关闭本轮时间窗口、释放运行态并确保下一轮从 idle 开始，而不是"只有停止后日志才可读"。」

配套跑测闭环里的取值：`$playLog = $playState.log_file`（原文 PowerShell 片段）。

**第 2 层：两个子命令各管什么** —— [C21] §4.（原文）：

> 「`log grep` 负责**查期望 marker**，`log trace` 负责**提取语义错误**；不要只搜一两个英文错误片段就断言"没有错误"。」

实际调用形态（原文）：

```powershell
& $editorCli --editor-instance $editorTarget log grep "\[SE Lua Guide\]" `
  --log-path $playLog --play-session $playSession --max-matches 200 --json

& $editorCli --editor-instance $editorTarget log trace `
  --log-path $playLog --play-session $playSession --json
```

参数语义（据示例反推，原文只用到不解释）：`--log-path` 指 `status` 返回的 `log_file`；`--play-session` 限定本轮会话；`--max-matches N` 限条数；`--platform server`（在 exec 探针那条里出现）限定端；`--json` 机器可读。

**第 3 层：人工浏览时手册建议搜的片段**（[C21] §6.，原文列表）：

```text
attempt to
stack traceback
not found
encoding is not valid
[SE Lua Guide][WARN]
```

**「哪些通道能被 `log grep` 取到」的回答**：手册**没有按「通道」枚举**，只说「本轮 `play_session` 的日志」。综合 §4.4 可以给出下面这张可操作的判断：

| 通道 | 进本轮日志文件（能被 `log grep` 取到） | 依据 |
|---|---|---|
| `print(...)` | **是**（直接证据：exec 探针 print 后按 marker grep） | 原文 [C21] §试玩中执行临时代码 |
| `LogService:Output/Info/Warn/Error/Log` | **几乎必然**，但无逐字证据 | 未在手册中确认（§8） |
| Lua 运行时错误 / `stack traceback` | **是**（手册让你 grep `attempt to`、`stack traceback`） | 原文 [C21] §6. |
| 编辑器自身输出 | 会混进来；手册要求按 `--play-session` 过滤 | 原文 [C21] §6.「避免上一轮或编辑器启动日志污染结论」 |
| 客户端 vs 服务端 | 同一 `log_file`，用 `--platform server/client` 与消息里的端标记区分 | 原文 [C21]（`--platform server`）+ 上一轮 [S11]「核对消息的 client/server 标记」 |

### 4.6 诊断栈：SE 里有两个来源

- **全局 `traceback()`**：[C1] 白名单原文「`traceback` | 等价于 `debug.traceback`」。**`debug` 库已被移除，但这个等价物是独立全局**。
- **日志里的 `stack traceback`**：[C21] §6. 让作者直接搜这个词，[C21] §常见错误 又说「真正的错误源通常在 **stack trace 中间**。要看调用栈中**第一个指向自己脚本的文件和行号**。」

**对 spoke 的直接含义（推导）**：`SpokeError.log` 现在写的是

```lua
local traceback = type(debug) == "table" and debug.traceback or nil
```

（`common/packages/spoke/runtime/spoke_error.lua:13`）—— 在 SE 里 `debug` 必然是 `nil`，所以**这行永远拿不到栈**，`SpokeError.log` 只能吐出裸消息。而 SE **有**全局 `traceback`。把来源扩成 `debug.traceback or traceback`（或更准确地：`(type(debug)=="table" and debug.traceback) or rawget(_G,"traceback")`）**不花任何代价就能在 SE 里拿到栈**。这是本次盘点里唯一一条「现有代码已经在退化、修法已经现成」的发现。

---

## 5. 等待原语：`Task`

### 5.1 五个函数（签名原文，[A-T] §函数）

`Kind: Service` · `Realm: common` · 引用数：「5 函数」、**0 事件**。

| 函数 | 签名 | 能否在主线程调用 | 原文说明 |
|---|---|---|---|
| `Spawn` | `Spawn(func: Function) -> Thread` | ✅ | 「创建一个任务协程并**立即恢复执行**。」 |
| `Defer` | `Defer(func: Function) -> Thread` | ✅ | 「创建一个任务协程并将其放入调度队列，**在当前帧结束后执行**。」 |
| `Cancel` | `Cancel(coro: Thread) -> Bool` | ✅ | 「取消一个由 Task 服务创建的任务协程。」 |
| `Delay` | `Delay(duration: Float, func: Function) -> Thread` | ✅ | 「创建一个任务协程，并在指定的延迟时间后恢复执行传入的函数。」 |
| `Wait` | `Wait(duration: Float) -> Float` | ❌ | 「暂停当前协程的执行，等待指定的时间后恢复。」返回「执行时过去的时间」 |

「能否在主线程调用」一列取自 **[C6] §3.7 Task 服务速查** 原表（`Task:Delay` «✅ 可以»、`Task:Spawn` «✅ 可以»、`Task:Wait` «❌ 必须在协程中»、`Task:Defer` «✅ 可以»）。

**`Task:Cancel` 是上一轮笔记没有的成员**（上一轮基于 [S5] 只记了四件套）。[A-T] §注意事项 原文：「`Spawn`、`Defer` 与 `Delay` **均返回 `Thread`**，可传给 `Cancel` 取消，或用 `coroutine.status(coro)`（注意：标准库 `coroutine` **必须用点语法** `coroutine.status`，禁止冒号语法 `coroutine:status`）查询状态。`Wait` 只能在协程内调用。」

那条「`coroutine.status` 必须点语法」是个很具体的坑：Lua 的 `coroutine` 是普通 table，冒号语法虽然能跑但手册明确禁止 —— 说明引擎可能把 `coroutine` 换成了带元表的代理。

### 5.2 `Task:Wait` 必须在协程内（原文，两处互证）

**[C6] §3.4**：

> 「因为公开 Task 文档**要求在协程内调用** `Task:Wait`。它只挂起当前协程 N 秒，等待结束后再恢复，不会让同一协程越过这行继续执行。」

示例里还留着被注释掉的错误行：

```lua
-- ❌ 错误：不能在主线程直接调用 Task:Wait
-- Task:Wait(2) -- 会报错！
```

**[C6] §常见错误** 再说一次：

> 「错误：在主线程调用 Task:Wait —— `Task:Wait` 只能在协程中调用。如果在 `main.lua` 顶层直接调用会**报错**。用 `Task:Spawn` 包裹。」

### 5.3 `Task:Delay` 不是「定时器」，是「到点后启动一个协程」

**[C6] §3.2** 原文：

> 「理解关键：`Task:Delay` **不会暂停代码**。它说"2 秒后帮我执行这个函数"，然后立刻继续往下走。」

`Task:Spawn` 同理不许误解（[C6] §3.3）：

> 「`Task:Spawn` 创建并立即恢复一个新的协程。协程可以理解为"一条可暂停、可恢复的执行线索"；它与其他任务**协作调度**，**不等于新建并行线程**。」

### 5.4 与 `BindableEvent.Wait` 的关系

**[A-BE] §函数 → Wait**（原文）：

> 「签名：`Wait(duration?: Float) -> Any`（事件参数）
> 在协程中等待事件。事件触发时，**第一个返回值为 `true`**，后续返回值是事件携带的数据；**超时时返回 `false` 和 `"Timed out"`**。接收单个事件载荷时使用 `local success, payload = event:Wait(duration)`，先检查 `success`，再处理 `payload`。」

还有一条很容易踩的（[A-BE] 的提示块，原文）：

> 「`success` 是**等待是否由事件成功唤醒**的标志，不是事件载荷；载荷本身可以为 `false` 或 `nil`。**不能仅以返回值不为 `nil` 判断成功**，因为超时返回的 `false` 同样不为 `nil`。」

与 `Task:Wait` 的关系：**两者都要求「处在可挂起的协程中」**，但 `Task:Wait` 等的是**时间**，`BindableEvent.Wait` 等的是**事件**（带可选超时）。[C6] 开头原文：「`BindableEvent` 公开 `Connect`、`Once`、`Fire` 和可选超时的 `Wait(duration)`；**调用 `Wait` 的代码必须处在可挂起的协程中**。」

[A-BE] §注意事项 再补两条：BindableEvent 只能 `game:CreateUnit` / `World:CreateUnit` 创建，「不能使用构造式直接新建」；`Wait` 的时长参数能限制挂起时间，但「调用前应确认事件实例本身仍然有效」。

### 5.5 与 `coroutine` 的关系：可用，但手册劝你别直接用

- **[C1] 白名单**：`coroutine` | 「协程标准库；**入门异步优先使用第 6 章的 Task 服务**」。
- **[C6] §事件系统核心 API** 与 §3.6 都强调 Task 是官方推荐路径；同一段又说「不要求新手直接操作 `coroutine`」（[C1] 表下补充句）。
- **未在手册中确认**：用 `coroutine.create` 造出来的协程能不能调用 `Task:Wait`（[A-T] 只说「在协程内」，没界定协程的来源）。见 §8。

### 5.6 `TimerService`：周期性定时器，但不是帧入口

**[A-TS] §函数 → CreateTimer**（原文）：

> 「签名：`CreateTimer(repeatCount: Int, interval: Float, execute: Bool, func: Function) -> Timer`
> 创建一个新的计时器对象，用于按指定间隔重复执行回调函数。`repeatCount=-1` 表示无限循环；`repeatCount=1` 表示执行一次。**不要把 `repeatCount=0` 当作无限循环**示例使用。」

[A-TS] §注意事项：「`CreateTimer` 会在创建时**自动启动** Timer；`execute` 只控制是否在创建后额外立即执行一次回调，`false` 表示首次回调等待 `interval`。不要在 `CreateTimer` 后重复调用 `Start`。」

**[C6] §Timer 参数说明** 给了它和 Heartbeat 的分工：

> 「除了用 **Heartbeat 自己实现周期逻辑**，SE 还提供了 `TimerService`，用起来更直观。」

同一处还有一句是本票的关键否定证据：

> 「或者直接用 `TimerService:CreateTimer`，它用整数表示重复次数；**定时触发仍受调度影响，不保证毫秒级准点**。」

**推导**：`TimerService` 的间隔按秒（Float）而不是帧，且手册自认「不保证准点」。**它不是「每帧一次」的替代品**；用 1/30 秒的 `CreateTimer` 去做帧节拍会和 Heartbeat 漂移打架。

### 5.7 `Signal`：同端事件，**没有 Wait**

**[A-SIG] §函数** 只有四个：`New()` / `Connect(func)` / `Once(func)` / `Fire(args?: Any)`。

**[C6] §事件系统核心 API** 原文：「`Signal.New()` 创建同一运行端内、只由 Lua 持有的轻量事件信号」「Signal 没有 `Wait()`，不要从其他 Lua 引擎照搬 `signal:Wait()`。」

`Fire` 的单参数限制（[A-SIG] §注意事项）：「公开 Meta 的 `Fire` 只声明**一个可选 `args` 参数**，需要传多项数据时请打包成单个 Table。」`RemoteEvent` 同样（[C3]：「当前公开契约中，每次发送只有一个可选的 Any 参数」）。

---

## 6. 第 4 / 5 章：Game、Services 与 Unit 场景树（宿主侧的可挂点）

这一节回答的是「**SE 会给 spoke 提供什么宿主事件源**」，而不是「spoke 用了什么」。

### 6.1 `game` 与 `GetService`（[C4] §game 是全局入口，原文）

> 「`game` 是引擎默认注入的全局对象，不需要创建，也不需要 `require`。获取服务统一使用 `game:GetService("World")`……」
>
> 「Service 是**全局单例和功能接口**，不能 `.New()`，也不能 `CreateUnit("World")`。`CreateUnit` 用来创建 Unit，不用来创建 Service。」

Realm 三档（[C4] §Realm 与推荐运行端，原文）：`common`（两端都能取）/ `server`（只能 server）/ `client`（只能 client）。并且明确「Realm 只说明"这个类型在哪端可用"，**不等于业务上应该在哪端调用**」。

**判空是常规动作**：手册所有示例一律先判空再调用（`if not World or not Players or not RunService then ... return end`）。`GetService` 在什么情况下返回 `nil`（未加载？拼错？跨端？）**未在手册中确认**。

### 6.2 与本票相关的服务行（[C4] §常用服务速查，原文摘录）

| 服务 | Realm | 原文「新手推荐用法」 |
|---|---|---|
| `World` | common | server 创建/销毁场景 Unit；**双端可读服务器时间** |
| `RunService` | common | 双端判断环境、**监听 Heartbeat** |
| `Task` | common | 双端启动协程、延迟、等待 |
| `TimerService` | common | **需要固定次数计时器时使用** |
| `LogService`* | common（据 [A-LS] §概览） | 该表**未收录** LogService；其 Realm 以 API 页为准 |

\* 第 4 章的速查表没有 LogService 一行 —— 与「这不是完整 API」的自述一致（[C4] §常用服务速查）。

### 6.3 Unit 与生命周期事件（第 5 章 + [A-U]）

**[C5] §World 和 Unit**（原文）：

> 「World：通过 `game:GetService("World")` 获取的 Service，代表当前可见 Unit Tree 的**根节点**。
> Unit：场景对象在 Lua 中的抽象。球体、方块、触发器都是 Unit。」
>
> 「World 是一个**明确的跨 Kind 例外**：它的类型是 Service，但公开继承关系让它可以使用 `FindFirstChild` 等 Unit 层级能力。不要据此推断其他 Service 也是 Unit。」

**[A-U] §事件（6 个）** 的签名（原文）：

| 事件 | 签名 | 触发域 | 备注（原文） |
|---|---|---|---|
| `ChildAdded` | `ChildAdded(child: Unit)` | `local` | 「当节点新增一个直接子节点时触发」 |
| `ChildRemoved` | `ChildRemoved(child: Unit)` | `local` | 「当节点的一个直接子节点被移除时触发」+ 警告：回调里 `child` 可能已在销毁流程中，**不要继续调 `GetAttribute()`/`HasTag()`** |
| `DescendantAdded` | `DescendantAdded(descendant: Unit)` | `local` | 任意后代 |
| `DescendantRemoving` | （同页，签名同族） | `local` | — |
| `AncestryChanged` | `AncestryChanged(child: Unit, oldParent: Unit)` | `local` | 祖先链变化 |
| **`Destroying`** | **`Destroying()`** | `local` | 「监听 `Destroying`」，**无参数** |

`Destroy()` 的契约（[C5] §常见错误，原文）：「对象被 `Destroy()` 销毁后，**旧引用会失效**。访问已销毁对象的属性会出错。」

**推导（这才是本票对 spoke 最有价值的一条）**：`Destroying()` 就是 SE 里 `MonoBehaviour.OnDestroy` 的对应物 —— 上游 Spoke 的 Auto 树在 `OnDestroy → Dispose`，`docs/integration-best-practices.md` 又明确写「宿主不会替你拆树……玩法结束、面板销毁时 dispose 对应的树」。所以 **`unit.Destroying:Connect(function() tree:dispose() end)` 是 SE 宿主侧的标准动作**，不需要新 API，只需要在适配层写一次。

### 6.4 第 4、5 章里与 spoke 无关的部分

`FindFirstChild` / `CreateUnit` / `CreateAsset` / `ModelUnit.Position` / `ModelBindParent` / `WeldConstraint` / `SetAttribute` 这些是**玩法实体建模**用的，与响应式运行时无关。唯一需要记住的建模约束是 [C5] §常见错误 的「FindFirstChild 只返回第一个」「同名对象」两条 —— 那是**宿主业务**的命名纪律，不是 spoke 的。

---

## 7. 对照表：spoke 真正需要哪几项

### 7.1 spoke 当前形态（先把前提钉死，全部来自本仓）

| 事实 | 出处 |
|---|---|
| Auto 树**零宿主回调**：`state.Set` 之后 `Batch → Release → TryFlush` 在同一调用栈里排空 | `docs/adr/0002-auto-mode-synchronous-flush.md`；`docs/spec.md` §3.6/§3.7 |
| Manual 树**需要外部节拍**：`tree:tick()` / `tree:flush()` 只能由调用方驱动 | `docs/spec.md` §3.6；`docs/integration-best-practices.md` §生命周期 |
| Manual 树的现成配方是 `EVENT.REPEAT_TIMEOUT` | `docs/spec.md` §7 示例（「In an Eggy EVENT.REPEAT_TIMEOUT callback: `tree:flush()`」） |
| ADR 0002 的前提是「**宿主无每帧回调**，`EVENT.REPEAT_TIMEOUT` 是唯一重复原语」 | `docs/adr/0002-auto-mode-synchronous-flush.md` 第 7 行 |
| 核心**不得**注册 `EVENT.REPEAT_TIMEOUT`、不得 `SetTimeOut`、不得读宿主全局 | `docs/spec.md` §7 末句 |
| `Ticker` 的 `OnTick` 是**树内**tick 回调（`ctx:tick_next()`），不是定时器 | `docs/spec.md` §3.5；`common/packages/spoke/runtime/ticker.lua:234` |
| `SpokeRuntime._clock` 是**自增序号**，不是时间 | `common/packages/spoke/runtime/spoke_runtime.lua:14,37-41` |
| `SpokeError.log` 走 `print`，栈只在 `type(debug)=="table"` 时拼 | `common/packages/spoke/runtime/spoke_error.lua:11-17` |
| 核心零宿主依赖（`os.` / `game:GetService` / `RunService` / `EVENT.` 在 `common/` 中 0 命中） | 本次检索，见附录 A |

### 7.2 裁决表

| # | SE 能力 | 裁决 | 理由 |
|---|---|---|---|
| 1 | `RunService.Heartbeat:Connect` | **需要**（仅宿主适配层） | 全表唯一被官方称为「每帧触发一次」的入口（[C3] §逻辑帧时序）。Manual 树此前只能靠 `EVENT.REPEAT_TIMEOUT`，而该 API **在 SE 手册里 0 命中**（附录 A）——SE 下 Manual 树**没有别的节拍来源** |
| 2 | Heartbeat 的 `deltaTime` | **需要**（可选，同一处） | 「实际间隔可能波动」是原文（[C3] §逻辑帧时序），所以「一帧内多次写只渲染一次」的时间预算必须用累计 `deltaTime`，不能写死 `1/30`。上一轮笔记已给过同样的结论（`eggy-u5-lua-runtime.md` §16 第 2 条） |
| 3 | `World:GetServerTime()` | **不需要** | spoke 的 `_clock` 是**序号**不是时间（`spoke_runtime.lua:37-41`）。换成浮点秒会破坏「严格单调 + 可比较 + 无精度问题」的调度前提，且把宿主依赖塞进核心，违背「核心零宿主依赖 + 本机 `busted` 可跑」。见 §3.6 |
| 4 | `print` | **已经需要且已满足** | 白名单在册（[C1]），`SpokeError.log` 已经在用。SE 下**零改动可用** |
| 5 | 全局 `traceback()` | **需要（改进项）** | SE 移除 `debug` 但保留 `traceback`（[C1] 白名单）。现 `spoke_error.lua:13` 在 SE 下永远退化 —— **改一行就能把栈找回来**。见 §4.6 |
| 6 | `LogService`（含 `MessageOut` / `Info` / `GetLogHistory`） | **不需要**（核心）；测试/错误收集可选 | 它对 spoke 的增量是「结构化 context + 可枚举历史」。核心只需要「一条文本 + 可选栈」，`print` 已够。若将来要接自动化测试，走 `SpokeError.log` 这个已存在的替换点即可，**不必进核心** |
| 7 | `Task:Spawn` / `Defer` / `Wait` / `Delay` / `Cancel` | **不需要** | spoke 是**同步调度器**：flush 必须在宿主回调返回前完成（§2.6 的「同帧多事件不保证顺序」也不允许把 flush 推到别的回调里）。引入 `Task:Wait` 就等于让 Tick 跨帧，直接破坏 §3.6 的「Auto 树同步 inline flush」与「Manual `tick()` 恰好推进一步」的语义 |
| 8 | `TimerService:CreateTimer` | **不需要** | 「不保证毫秒级准点」（[C6] §Timer 参数说明），且间隔是秒不是帧；拿它做帧节拍会与 Heartbeat 漂移冲突 |
| 9 | `BindableEvent.Wait` | **不需要** | 需要协程（[A-BE]），同 #7 |
| 10 | `Signal` | **不需要** | spoke 的 `Trigger` 已覆盖同端事件（含 payload、一次性、批量通知）；`Signal` 连 `Wait` 都没有（[C6]） |
| 11 | `coroutine` | **不需要** | 同上；核心无异步 |
| 12 | `Unit.Destroying` / `ChildRemoved` / `AncestryChanged` | **需要**（仅宿主适配层） | 这是 SE 版 `OnDestroy → Dispose`（§6.3 推导）。`integration-best-practices.md` 已经要求「宿主不会替你拆树」，SE 现在**有了**一个可靠的自动挂点 |
| 13 | `World:FindFirstChild` / `CreateUnit` / 场景树建模 | **不需要** | 与响应式运行时无关（§6.4） |
| 14 | 「同帧多事件不保证顺序」 | **不是能力，是约束** | 它反向印证 ADR 0004 的 Auto 优先：能保证的只有**一个回调内部**的顺序（§2.6） |

### 7.3 逐条展开（只展开有争议的三条）

**(1) 帧节拍：需要，但只属于宿主适配层 —— 它不改变核心**

ADR 0002 把 `EVENT.REPEAT_TIMEOUT` 逐字否决为 **Auto 树的驱动**，理由写得很清楚：

> 「`EVENT.REPEAT_TIMEOUT` 帧节拍驱动（#4 调研的推荐）—— 宿主无每帧回调，这是唯一重复原语，但作为 Auto 驱动会让 flush 晚一拍，偏离上游"调度即排空"……已否决为核心驱动；作为 userland 帧节拍模式保留。」

SE 下这条推理的**前提**（「宿主无每帧回调」）**变了**：Heartbeat 就是一个真正的每帧回调。但**结论不变**，因为「晚一拍」的原因不是「回调不够快」，而是「回调总是发生在写之后」——Heartbeat 也一样。所以：

- ✅ **Manual 树获得了一个官方节拍源**：`Heartbeat:Connect(function(dt) tree:flush() end)`。这比 `EVENT.REPEAT_TIMEOUT` 好在三点：每逻辑帧一次（原文）、带 `deltaTime`（原文）、双端可用（原文）。
- ❌ **Auto 树仍然不该挂它**：Auto 树的价值正是「`state.Set` 返回时渲染已完成」，挂到 Heartbeat 上等于退回「晚一拍」。
- ⚠️ **核心一行不改**：适配层自己 `require` 宿主全局，核心继续零宿主依赖（spec §7 末句）。

**(2) 时间源：不需要，但「不需要」的理由要写清楚**

不是说 `GetServerTime()` 不好，而是 **spoke 要的不是时间**：

- `_clock` 被用作**排序键**（`SpokeRuntime._scheduled_trees` 的比较器、`next_timestamp()`）和**帧版本号**。它必须是**严格单调的整数**，且不能因为宿主暂停/时间回拨而倒流。
- `GetServerTime()` 返回 `Float` 秒（[A-W]），**单调性未确认**（§3.3）。用它做排序键，一旦出现同值（浮点分辨率内两棵树同 timestamp）或回退，`TreeQueue` 的排序就退化——而「按 spawn 时间戳稳定排序」是 spec §3.7 的显式契约。
- 如果将来真需要「每帧预算」（例如「一帧最多 flush N 毫秒」），正确来源是 **Heartbeat 的 `deltaTime` 累加**（在适配层算），不是去问宿主现在几点。

**(3) 日志：不需要 LogService，但一定要修 traceback**

`SpokeError.log` 是**已经设计好的替换点**（`SpokeError.log = function(message, cause)`，`default_logger` 也走它），且 `integration-best-practices.md` 明说「换 `SpokeError.log` 可接管日志」。所以：

- SE 下**默认路径直接可用**：`print` 在册、`type(print) == "function"` 为真。
- 唯一实际损失是**栈**：`debug` 被移除 → `type(debug) == "table"` 为假 → `suffix = ""`。而 SE 提供了全局 `traceback()`。**这是一行代码的修复，收益是 SE 下所有 fault / 振荡守卫日志都带栈。**
- `LogService` 的正确用法是「消费方自己替换 logger」，不是让核心 `game:GetService("LogService")`——后者会立刻打破「核心零宿主依赖 + 本机 busted 可跑」。

### 7.4 一句话裁决

> **一期只需要在「宿主适配层 + 一行 `SpokeError` 修复」上动手：`Heartbeat` 驱动 Manual 树并用 `deltaTime` 做预算、`Unit.Destroying` 挂 `tree:dispose()`、`traceback` 补栈。核心的调度器、`_clock`、Auto 语义一行不改；`Task` / `TimerService` / `LogService` / `Signal` / `GetServerTime` 全部不需要。**

---

## 8. 未确认项（查不到就是查不到，不要猜）

| # | 项 | 状态 / 说明 |
|---|---|---|
| 1 | `World:GetServerTime()` 的**时基**（epoch？服务端起算？逻辑帧累计？） | **未在手册中确认**。全站检索 `epoch`/`Unix`/`1970`/`服务器启动` 均 0 命中 |
| 2 | `GetServerTime()` 是否**单调**（会不会回退/跳变） | **未在手册中确认**。检索 `单调`/`回退`/`跳变` 0 命中（§3.3） |
| 3 | client 与 server 的 `GetServerTime()` 是否**同基准同值** | **原文没有逐字句**；由 [C3] 的倒计时设计与 [C22] 的 `roundEndTime - now` 代码**推导**成立（§3.4）。建议试玩中两端同打印验证 |
| 4 | `GetServerTime()` 的精度 / 分辨率 | **未在手册中确认**。类型只写 `Float` |
| 5 | `deltaTime` 是否有上下界、是否可能为 0 或超长帧 | **未在手册中确认**。[C3] 只说「实际间隔可能波动」 |
| 6 | 同一帧内 Heartbeat 是否**保证只调用一次**、多个连接之间的顺序 | **未在手册中确认**。[C6] 只说「不要假设先注册的回调先执行」 |
| 7 | Heartbeat 回调里修改 Unit 属性 / EUI 文本，是否**当帧生效** | **未在手册中确认**。手册从未讨论「写入到渲染」的时机 |
| 8 | `LogService:Info/Warn/Error` 的输出是否落进 `log_file` | **未在手册中确认**（§4.4 第 2 条的第三条边）。`print` ➜ `log_file` 已证实 |
| 9 | `print` 是否触发 `MessageOut` | **推导**（[C21] 的「递归日志风暴」警告），无逐字句 |
| 10 | `log grep --platform` 的完整取值集合（`client` / `server` / 其它） | **未在手册中确认**。全文只出现 `--platform server` 一例 |
| 11 | 用 `coroutine.create` 造的协程能否调用 `Task:Wait` | **未在手册中确认**。[A-T] 只说「在协程内」 |
| 12 | `Task:Delay(duration, fn)` 的恢复粒度（按 `deltaTime` 判定？最近的帧？） | **未在手册中确认**。[A-T] 只说「延迟时间后恢复」 |
| 13 | `Task:Defer` 的「当前帧结束后执行」是否等价「下一帧开始时」 | **未在手册中确认**。原文只有「在当前帧结束后执行」 |
| 14 | SE 是否存在 `EVENT.REPEAT_TIMEOUT` / `SetTimeOut` 等旧帧同步 API | **未在手册中确认**。全部 SE 页面检索 0 命中；只在**原点版** LuaAPI 文档（`o_env`/`o_prof`）里出现 `LuaAPI.enable_developer_mode` 等旧 API，而 [C1] §来源优先级 明确两套 API 不可互通 |
| 15 | `RunService` 是否有 `BindToRenderStep` 之类的替代帧入口 | **未在手册中确认**。[A-RS] 只有 5 事件 / 4 函数（`IsClient`/`IsServer`/`IsStudio`/`WaitForDebugger`），无其它成员 |
| 16 | 每帧 Lua 预算 / 单次执行时限 / 内存上限 | **未在手册中确认**（沿用上一轮 `eggy-u5-lua-runtime.md` §14 的结论，本次复查无新增页面） |
| 17 | Heartbeat 在**编辑器试玩外**（已发布地图）是否同样触发 | **未在手册中确认**。[A-RS] 的触发域只标 `local`，`IsStudio()` 的存在暗示试玩是特殊环境 |

---

## 附录 A：检索记录（说明「没有」是查过的）

抓取范围：教程页 7 份（[C1][C3][C4][C5][C6][C21][C22]）+ API 页 10 份（[A-RS][A-W][A-T][A-TS][A-LS][A-MT][A-SIG][A-BE][A-CONN][A-U]）+ 全站 ToC 索引。

| 检索词 | 范围 | 结果 |
|---|---|---|
| `REPEAT_TIMEOUT` / `SetTimeOut` / `onTick` / `OnTick` | 全部 SE 页面 | **0**（仅 `LuaAPI` 在原点版页 `o_env`/`o_prof` 出现） |
| `每帧` / `逐帧` | 全部 | 命中集中在 [C3]、[A-RS]、[C21]（见 §2） |
| `Heartbeat` | 全部 | [C3]、[C6]（仅一句「除了用 Heartbeat 自己实现周期逻辑」）、[C21]、[C22]、[A-RS] |
| `单调` / `时基` / `时间戳` / `回退` / `跳变` | 全部 | **0**（`回退` 仅命中 HUD 文案） |
| `MessageOut` / `LogService` | 全部 | [C21]、[A-LS]、[A-MT]（+ ToC 索引） |
| `--platform` | [C21] | 1 处（`--platform server`） |
| `Task:` / `协程` | 全部 | [C6] 为主线，[A-T] 给签名 |
| `traceback` | 全部 | [C1] 白名单 1 行（「等价于 `debug.traceback`」） |
| `os.` / `game:GetService` / `RunService` / `EVENT.` | **本仓 `common/`** | **0** —— 核心确实零宿主依赖 |

## 附录 B：抓取与解析（可复现）

正文在 `<main>` 之后；表格按 `<tr>/<td>` 还原为 ` | ` 分隔并夹在 `<<<TABLE>>>` 标记里（否则多列表格会被压成一行）。注意 bash 里的临时目录是 MSYS 写法，Windows 原生 python 不认，传入前先换成 `C:\...` 形式的 Windows 路径。

```powershell
$py  = "$env:LOCALAPPDATA\dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
$dst = "$env:TEMP\u5"
curl.exe -sSL --max-time 60 "https://u5-creator.s3.game.163.com/manual/se/lua/04-game-and-services.html" -o "$dst\ch04.html"
& $py "$dst\extract2.py" "$dst\ch04.html" "$dst\ch04.txt"
```

`extract2.py` 的关键三步：① 切出 `<main>...</main>`；② 每个 `<table>` 单独渲染成 `<<<TABLE>>>` … `<<<END TABLE>>>` 块，行内单元格以 ` | ` 连接；③ 其余片段按 `</p></div></li></h1-6></pre>` 断行、`html.unescape`、合并空白。

**API 页 URL 的取法**：全站侧边栏里有一份「类型名 -> 路径」的映射（本文记作 [TOC]），例如 `LogService -> /se/game_api/service/LogService`、`Task -> /se/game_api/service/Task`。直接 `curl` 该路径 + `.html` 即可，无需猜文件名。
