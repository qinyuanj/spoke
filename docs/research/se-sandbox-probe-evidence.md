# SE 真机沙盒探针：`_VERSION`、`__mode`、表键

**取证日期**：2026-11-19（Asia/Shanghai）
**来源**：wayfinder ticket [真机沙盒探针：_VERSION、__mode、表键 三事实](https://github.com/qinyuanj/spoke/issues/19)
**环境**：editor-cli 0.20.17（commit `184bb04`）· SE 编辑器实例 pid 40052 · 地图《钓鱼怎么这么危险啊喂！》（`6aab8e60ee615830184f4963`）· 试玩会话 `062f495`（server）与 `7b2d8ea`（client），会话日志 `editor_40052.log`（路径取自 `editor-cli status --json` 的 `log_file`）

本笔记关闭 `docs/research/eggy-u5-lua-runtime.md` 留下的三处空白：§5（Lua 版本）、§3（表键）、§15.1（`__mode` 弱表）。

---

## 方法

- **不建脚本工程、不 push**：探针 [probe.lua](../../tools/se-sandbox-probe/probe.lua) 以
  `editor-cli exec --platform server|client --file` 注入试玩运行时，跑完不在地图上留任何文件，
  因此没有要回滚的改动。跑法见 [README.md](../../tools/se-sandbox-probe/README.md) 与 [run.ps1](../../tools/se-sandbox-probe/run.ps1)。
- **证据只认日志行**：`log grep '\[WF-PROBE\]' --play-session <id>` 取回，两次都是
  `BEGIN … END` 完整帧（`matches=17`，`errorCount=0`、`warningCount=0`）。
- **沙盒确实生效**：`__gc` 被引擎自己的 `setmetatable` 包装拒绝，报错位置是
  `[string "sdk.common.lua"]:603` —— 片段走的是引擎包装后的全局，不是裸 Lua 解释器。

## 三条结论

### 1. 版本：`_VERSION == "Lua 5.4"`

两端字符串一致，且配套观测互相印证：`1 << 3` 得 `8`（位运算存在）、
`math.type(1)` 得 `integer`、`math.maxinteger` 得 `9223372036854775807`（64 位整数）。

**对 spoke 的含义**：运行时已依赖的 5.3 门槛（`packed_tree_coords.lua` 的位运算、
`spoke_tree.lua:112` 的 `-math.maxinteger`）在 SE 成立；5.1 / LuaJIT 的替代方案整条
分支作废，不需要 `bit32` 也不需要重写坐标比较。

### 2. 弱表：`__mode` 生效，`__gc` 被显式拒绝

`setmetatable({}, { __mode = "k" })` 不报错；`getmetatable` 读回 `__mode = "k"`；
放入一个 table 作键、丢弃外部引用、`collectgarbage("collect")` 之后表空了
（`hold_after_gc=false`）。同一行白名单里的 `__gc` 则直接报错：
`Cannot set metatable with __gc fields`。

**对 spoke 的含义**：手册「不可使用 `__mode` 和 `__gc` 域」这句只对 `__gc` 成立，
弱表是可靠原语；以弱表做缓存/索引（Cleanup 索引、handle 表、订阅者表）不会退化成强引用。
`__gc` 仍然不能碰。

### 3. 表键：任意类型合法

`t[{}] = 1` 写入与读回都通过；布尔键、浮点键同样通过。

**对 spoke 的含义**：SE 没有原点版「表的键只能是数字或字符串」的收缩，也不需要
`dict()`。上游以对象为键的字典（`Dictionary<Epoch, ...>` 一类）可以直接映射成 Lua table。

## 证据行原文

### server（会话 `062f495`）

```text
[11:38:54.144] [info/server] "[WF-PROBE] BEGIN se-sandbox-probe"
[11:38:54.144] [info/server] "[WF-PROBE] F0 _VERSION=Lua 5.4"
[11:38:54.145] [info/server] "[WF-PROBE] F0 collectgarbage=function"
[11:38:54.147] [info/server] "[WF-PROBE] F0 math.maxinteger=9223372036854775807"
[11:38:54.148] [info/server] "[WF-PROBE] F0 math.type(1)=integer"
[11:38:54.148] [info/server] "[WF-PROBE] F0 shift_1<<3=true:8"
[11:38:54.150] [info/server] "[WF-PROBE] F1 table_key_write=true err=nil"
[11:38:54.151] [info/server] "[WF-PROBE] F1 table_key_read=true value=obj"
[11:38:54.151] [info/server] "[WF-PROBE] F1 boolean_key=true:bool"
[11:38:54.151] [info/server] "[WF-PROBE] F1 float_key=true:float"
[11:38:54.153] [info/server] "[WF-PROBE] F2 setmetatable_mode=true err=none"
[11:38:54.154] [info/server] "[WF-PROBE] F2 metatable_seen=table mode=k"
[11:38:54.155] [info/server] "[WF-PROBE] F2 hold_before_gc=true"
[11:38:54.157] [info/server] "[WF-PROBE] F2 forced_collect=true"
[11:38:54.157] [info/server] "[WF-PROBE] F2 hold_after_gc=false"
[11:38:54.160] [info/server] "[WF-PROBE] F2b setmetatable_gc=false err=[string "sdk.common.lua"]:603: Cannot set metatable with __gc fields"
[11:38:54.161] [info/server] "[WF-PROBE] END se-sandbox-probe"
```

### client（会话 `7b2d8ea`）

逐行同值，仅时间戳与平台前缀不同：

```text
[11:39:54.713] [info/client] "[WF-PROBE] BEGIN se-sandbox-probe"
[11:39:54.714] [info/client] "[WF-PROBE] F0 _VERSION=Lua 5.4"
[11:39:54.716] [info/client] "[WF-PROBE] F0 collectgarbage=function"
[11:39:54.717] [info/client] "[WF-PROBE] F0 math.maxinteger=9223372036854775807"
[11:39:54.717] [info/client] "[WF-PROBE] F0 math.type(1)=integer"
[11:39:54.717] [info/client] "[WF-PROBE] F0 shift_1<<3=true:8"
[11:39:54.719] [info/client] "[WF-PROBE] F1 table_key_write=true err=nil"
[11:39:54.720] [info/client] "[WF-PROBE] F1 table_key_read=true value=obj"
[11:39:54.720] [info/client] "[WF-PROBE] F1 boolean_key=true:bool"
[11:39:54.723] [info/client] "[WF-PROBE] F1 float_key=true:float"
[11:39:54.724] [info/client] "[WF-PROBE] F2 setmetatable_mode=true err=none"
[11:39:54.726] [info/client] "[WF-PROBE] F2 metatable_seen=table mode=k"
[11:39:54.727] [info/client] "[WF-PROBE] F2 hold_before_gc=true"
[11:39:54.835] [info/client] "[WF-PROBE] F2 forced_collect=true"
[11:39:54.836] [info/client] "[WF-PROBE] F2 hold_after_gc=false"
[11:39:54.838] [info/client] "[WF-PROBE] F2b setmetatable_gc=false err=[string "sdk.common.lua"]:603: Cannot set metatable with __gc fields"
[11:39:54.839] [info/client] "[WF-PROBE] END se-sandbox-probe"
```

## 边界

- 探针跑在**编辑器试玩**运行时，不是已发布地图的运行时。发布态是否同一套沙盒仍未证
  （地图 fog 里的「`Heartbeat` 在已发布地图里是否同样触发」同属此类）。
- 注入路径是 `exec` 而非「工程目录里 `require` 一个文件」；两者共用同一套引擎包装
  （`__gc` 的报错位置为证），但 `require` 的目录规则不在本票范围。
- `collectgarbage` 两端都是 `function` —— 白名单没列它，但可用，弱表判定因此不依赖
  分配压力兜底。
- 唯一暴露的引擎自我包装细节：`setmetatable` 错误里的文件名是 `sdk.common.lua` 第 603 行，
  说明沙盒包装层以字符串 chunk 形式存在。
