# SE 沙盒探针（wayfinder ticket #19）

一次 SE 试玩里取三个事实，决定 spoke 能不能在 SE 宿主加载：

1. `_VERSION` 的精确字符串（最低要 5.3；是 5.1 / LuaJIT 则整个移植方案要重估）。
2. `setmetatable({}, { __mode = "k" })` 是被静默忽略、报错，还是正常生效。
3. `local t = {}; t[{}] = 1` 是否合法（原点版"表的键只能是数字或字符串"的收缩在 SE 是否存在）。

## 不碰地图

探针走 `exec --platform server --file probe.lua`，注入的是运行时的 Lua 片段，
**不写脚本工程、不 push、不改地图内容**，所以没有要回滚的改动。地图只承载一次
试玩会话：起、停各一次，脚本自己关掉它启动的编辑器实例。

## 跑法

```powershell
pwsh -File .\tools\se-sandbox-probe\run.ps1 -Map <地图 id 或地图名>
```

- 目标地图必须是 SE（`status --json` 的 `editor_mode == "se"`），脚本会先断言。
- `start` 返回的 `ready` 只是注册表层面的“进程已登记”：MCP 端口和图都可能还没就绪，此时 `play start` 会拿到 `-32601 method not found: run_playtest`。脚本先等到 `role=editor / lifecycle=map / ready=true / edit_mode=true` 再起试玩，并对该错误做有限重试。
- 需要一台没人在编辑的图：脚本会先看实例列表，已开着就复用，不会重复启动。
- 收尾固定执行 `play stop` 并轮询回 `idle`；只有本脚本启动的实例才 `stop`。

## 读结果

```text
[WF-PROBE] BEGIN se-sandbox-probe
[WF-PROBE] F0 _VERSION=...
[WF-PROBE] F0 collectgarbage=function|nil
[WF-PROBE] F0 math.maxinteger=...
[WF-PROBE] F0 math.type(1)=integer|no-math.type
[WF-PROBE] F0 shift_1<<3=true:8
[WF-PROBE] F1 table_key_write=true err=nil
[WF-PROBE] F1 table_key_read=true value=obj
[WF-PROBE] F1 boolean_key=true:bool
[WF-PROBE] F1 float_key=true:float
[WF-PROBE] F2 setmetatable_mode=true err=none
[WF-PROBE] F2 metatable_seen=table mode=k|n/a
[WF-PROBE] F2 hold_before_gc=true
[WF-PROBE] F2 forced_collect=true
[WF-PROBE] F2 hold_after_gc=false
[WF-PROBE] F2b setmetatable_gc=true err=none
[WF-PROBE] END se-sandbox-probe
```

判据：

| 观测 | 结论 |
|---|---|
| 有 `BEGIN` 无 `END` | 片段被截断或中途报错，本轮作废 |
| `F2 setmetatable_mode=false` | `__mode` 在 set 时被拒绝（报错） |
| `F2 metatable_seen=table mode=n/a` | `__mode` 在 set 时被剥掉 |
| `F2 hold_after_gc=true` 且 `forced_collect=true` | `__mode` 被静默忽略，弱表退化为强表 |
| `F2 hold_after_gc=false` | 弱表正常生效 |

`F2b` 是同一行白名单里的 `__gc`，用来区分"整个元表域被过滤"还是"只有 `__mode` 被处理"。
