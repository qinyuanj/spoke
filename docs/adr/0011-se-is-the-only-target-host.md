# 目标宿主是 SE 世界编辑器：单宿主、不写宿主抽象层、版本只写文档

> **Status: superseded by [ADR 0014](0014-general-purpose-lua-54-library.md)** —
> 本仓已移除蛋仔 SE 绑定并转为通用 Lua 5.4 库；正文保留历史记录。

spoke 最初的叙述是按**原点版（帧同步）**蛋仔宿主写的：宿主全局是 `GlobalAPI` / `GameAPI` /
`SetTimeOut` / `EditorAPI`，唯一的重复原语是 `EVENT.REPEAT_TIMEOUT`，集成范式还带着"宿主没有
每帧回调"的前提句（ADR 0002 / ADR 0004）。原点版与 **SE（世界编辑器）**是蛋仔的两个**并行编辑器**，
不是新旧版本；本仓现在只服务后者。

一手事实见 `docs/research/eggy-u5-lua-runtime.md`（沙盒与语言环境）、
`docs/research/se-host-capabilities.md`（帧节拍 / 时间源 / 日志 / 等待原语的逐项裁决），
真机观测见 `docs/research/se-sandbox-probe-evidence.md`（`_VERSION` / `__mode` / 表键）。

## 决策

1. **SE 是唯一目标宿主。** 原点版不再服务，也不为它保留任何分支性写法。"继续服务原点版地图"
   已被 wayfinder 的地图列为 Out of scope：要做是另起一张 effort，不是本仓的一个模式。
2. **SE 与原点版是并行编辑器，不是新旧版本。** 所以这次既不是"升级"也不是"回归"：不存在兼容
   期，也就没有兼容层要维护。ADR 0002 / 0004 / 0005 / 0009 里的原点版举例按历史记录读，标题
   下的那行指针只负责把读者导到这里。
3. **不写宿主抽象层。** 单宿主下，"同时支持两套宿主"的抽象层没有第二个实现来验证：不引入
   `spoke.env` 能力探测，不加启动门禁。代价写明白——原点版若日后回归，是另一次 effort，
   不是一个配置开关。核心包之外要不要有宿主层、边界在哪，另有裁决（#22）；本条只管核心包
   内不出现宿主判断。
4. **版本只写文档，不进门禁。** SE 手册未声明 Lua 版本；沙盒实测 `_VERSION == "Lua 5.4"`
   （真机探针，见 `docs/research/se-sandbox-probe-evidence.md`）。库只用到 5.3 起的语言特性
   （位运算、`math.maxinteger`），所以文档把下界写作 ≥5.3，并要求接入前先 `print(_VERSION)`
   取证，而不是在运行期探测。

叙事迁移（哪些文件、改成什么）的清单见
[仓库叙事迁移口径：词条、spec、指南、skill](https://github.com/qinyuanj/spoke/issues/21)。

## Considered Options

- **双宿主（SE + 原点版）** — 否决：两套 API 面不同，双宿主等于把宿主判断铺进每个公共面，
  而收益为零——没有第二个消费方要用原点版。
- **库内宿主抽象层（`spoke.env` + 能力探测）** — 否决：单宿主下它只有一种实现，探测结果恒定，
  等于把不可测的分支写进核心包。
- **启动门禁（版本不足就报错退出）** — 否决：宿主没有统一的启动入口，核心包的定位是纯数据与
  调度，不该在加载时做宿主环境裁决。
- **改写旧 ADR 的正文** — 否决：ADR 的价值是"当时基于什么事实做的决定"，改写会抹掉可审计的
  推理链；旧 ADR 只加一行指针，正文不动。

## Consequences

- 活文档（`README.md`、`AGENTS.md`、`CONTEXT.md`、`docs/spec.md`、接入指南与最佳实践、
  `.agents/skills/spoke/`）一律改成 SE 口径；历史文档（`docs/adr/`、`docs/research/`、
  `tools/se-sandbox-probe/README.md`）只在必需处加题注或指针，正文不动。
- 词表随之切换：`game:GetService`、`RunService.Heartbeat`、EUI；`monopoly` 从"同宿主姊妹项目"
  退为"原点版宿主上的前身"。`蛋仔` 作为产品名保留。
- 核心包一行不改：ADR 0002 / 0004 的 Auto-first 结论在 SE 下不变。变的是 ADR 0002 的**前提**
  （"宿主无每帧回调"在 SE 下不成立，SE 有 `RunService.Heartbeat`），而 Auto 树继续同步 inline
  flush，`Heartbeat` 只配驱动 Manual 树。
- 沙盒一致性有两条腿：每次提交跑本地受限全局 lane（`busted --run=sandbox`），真机沙盒由一次性
  探针证明（`docs/research/se-sandbox-probe-evidence.md`）。
