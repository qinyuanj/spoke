# SE 真机探针：关局时是否逐 Unit 触发 `Destroying`

**取证日期**：2026-11-19（Asia/Shanghai）
**来源**：wayfinder ticket [真机探针：关局 / 换场景是否逐 Unit 触发 Destroying](https://github.com/qinyuanj/spoke/issues/28)
**环境**：editor-cli 0.20.17（commit `184bb04`）· SE 编辑器实例 pid 44772（http port 19857）· 地图《钓鱼怎么这么危险啊喂！》（`6aab8e60ee615830184f4963`）· 试玩会话 `0578951`（round 1）/ `484d69c`（round 2）/ `bc8e935`（round 3）· 会话日志 `editor_44772.log`（路径取自 `editor-cli status --json` 的 `log_file`）

本笔记关闭 `#25` 留下的唯一一条「形状已经依赖、但未取证」的事实：关局时逐对象 `Destroying` 是否够用。

---

## 方法

- **不建脚本工程、不 push**：三个探针以 `editor-cli exec --platform server|client --file` 注入试玩运行时，跑完不在地图上留文件，因此没有要回滚的改动。探针源码与跑法见
  [tools/se-teardown-probe/README.md](../../tools/se-teardown-probe/README.md)。
- **证据只认日志行**：`log grep '\[WF-TD…\]' --play-session <id>` 取回。三轮都是 `FRESH_COMPLETE`（`matchCount` 12 / 28 / 4，`errorCount=0`、`warningCount=0`）。
- **阳性对照**：round 1 的 `WFTD_CONTROL` 在会话还活着时 `Destroy()`，证明连接与 `print` 通路可用；round 3 再补一次**跨 chunk**对照，证明注入脚本结束后连接仍然活着。
- **日志在关局瞬间仍可写**：每一轮日志最后一行都是引擎自己写的 `playtest stop, id=<session>`，时间戳晚于本轮所有 marker。所以「关局后没有 `DESTROY` 行」不是日志管线先死掉。

### 三轮各测什么

| 轮次 | 会话 | 测什么 |
|---|---|---|
| round 1 | `0578951` | 4 个脚本创建的 Unit（含一组父子）+ 2 个地图自带 Unit，两端各 7 个连接；关局后有没有 `DESTROY` |
| round 2 | `484d69c` | 显式销毁父节点时子节点会不会各自触发（连级销毁）、地图自带 Unit 能否接受连接、`World` 根节点有没有 `Destroying` |
| round 3 | `bc8e935` | 一个 chunk 建 Unit 并连接、4.4 秒后另一个 chunk 销毁它 —— 证明注入的连接不会随 chunk 结束而失效 |

---

## 结论

### 1. 关局**不**逐 Unit 触发 `Destroying`：零触发，连 `World` 根节点都没有

轮两轮、两端一致：`play stop` 之后，所有活到关局的连接**一个都没响**——round 1 是 4 个脚本 Unit + 2 个地图 Unit（server 45 个子节点 / client 91 个），round 2 是 `World` 根 + `WFTD2_KEEP_1/2`。

**对 spoke 的含义**：`#25` 形状的前提（「关局时每个活着的 Unit 都会收到自己的 `Destroying`」）**不成立**。`spoke_eggy` 的 `is_alive` 在关局时**永远不会翻 false**，所以「翻 false → Auto 刷一次 → dispose」这条关局路径在真机上不会被走到。

### 2. 关局**没有引擎信号可挂**，所以包级 teardown 总线也无处可接

`#28` 的产出二选一里，「需要一个包级关局点」并不是加上一个 `Trigger` 就行——本探针证明关局那一刻**引擎不调用任何 author 回调**（连根节点的 `Destroying` 都不触发）。总线若只是「自造 `Trigger` + 消费方手动 `invoke`」，触发者仍然是消费方自己，与直接 `dispose` 手里的 handle 等价——这正是 `#25` 判定「不做总线」的那条理由，现在它有了真机证据。

**对 spoke 的含义**：`#25` 的「关局 / 换场景总线不做」**维持**，但理由从「逐对象 `Destroying` 够用」换成「关局时引擎不发任何信号，总线也没有触发源」。要变的不是形状，是 `is_alive` 的**文档边界**：它只覆盖「Unit 被显式销毁（含级连）」，不覆盖关局。

### 3. 回调里 `Name` 还能读，但对象**已经脱树**

`Destroying` 回调里：`unit.Name` 读得到（`nameOk=true`，值就是创建时的名字）；`unit.Parent` **已经是 nil**（`parentIsNil=true`）；`unit:IsDescendantOf(world)` 为 **false**。

**对 spoke 的含义**：`EggyAPI.lua:7825` 的注释「当单位即将被销毁时触发，此时单位仍存在于层级树中」在真机上**不成立**。回调里可以读自身标量属性（`Name` / `AssetId`），但**不能沿父链往上走**——任何「顺着 `Parent` 找所属树」的收尾逻辑在 `Destroying` 里会拿到 nil。`speak_eggy` 的 handle 必须在连接时就把自己需要的东西闭包住，不能依赖回调时刻的树。

### 3b. 显式销毁**会**级连，且顺序是父在前、子在后

`parent:Destroy()` 之后：`seq=1 cascade-parent` → `seq=2 cascade-childA` → `seq=3 cascade-childB`，三个各自触发、各自能读到 `Name`。地图自带 Unit（`InteractSystem_InteractTagService__`）同样能接受连接并触发。

**对 spoke 的含义**：逐对象 teardown 对「Unit 被真正销毁」这条路径是够的；不够的只有关局这一条。

### 4. 「换场景」：没有 Unity 式场景管理器；最近的是 `TeleportService`，而它在编辑器里不生效

手册里没有运行时场景加载 / 卸载入口。最接近 `UnitySignals.NotifySceneTeardown` 对应场景的是 `TeleportService.TeleportAsync(mapId, players, teleportOptions)`：`mapId` 传 `'SELF'` 表示当前地图的其他服务器实例，**多关卡地图可传关卡 ID 传送到指定关卡**——这就是 SE 版的「换场景」。

但该条目的描述明确写着「**编辑器环境下不会生效**」。所以**第 3 问在编辑器试玩里无法重复第 1 步**：换场景路径既没有证据，也不具备在本环境取证的条件。

---

## 证据行原文

### round 1 —— server（会话 `0578951`）

```text
[13:58:20.259] [info/server] "[WF-TD] BEGIN se-teardown-probe"
[13:58:20.259] [info/server] "[WF-TD] REALM world=true"
[13:58:20.267] [info/server] "[WF-TD] CONTROL destroyed"
[13:58:20.269] [info/server] "[WF-TD] SCENE worldChildren=45 watched=2"
[13:58:20.269] [info/server] "[WF-TD] ARMED count=7"
[13:58:20.272] [info/server] "[WF-TD] DESTROY control name=WFTD_CONTROL nameOk=true parentIsNil=true parentOk=true parentName=<nil> parentNameOk=true descendantOfWorld=false ancOk=true"
```

### round 1 —— client（会话 `0578951`）

```text
[13:58:20.767] [info/client] "[WF-TD] BEGIN se-teardown-probe"
[13:58:20.769] [info/client] "[WF-TD] REALM world=true"
[13:58:20.776] [info/client] "[WF-TD] CONTROL destroyed"
[13:58:20.778] [info/client] "[WF-TD] SCENE worldChildren=91 watched=2"
[13:58:20.779] [info/client] "[WF-TD] ARMED count=7"
[13:58:20.789] [info/client] "[WF-TD] DESTROY control name=WFTD_CONTROL nameOk=true parentIsNil=true parentOk=true parentName=<nil> parentNameOk=true descendantOfWorld=false ancOk=true"
```

关局（`13:58:34.921` 起 `playtest stop, id=0578951`）之后：**没有任何 `DESTROY` 行**。7 个连接（4 脚本 Unit 含一组父子、2 个地图 Unit、1 个阳性对照）全部沉默，两端一致。

### round 2 —— 两个平台同形

```text
[13:59:30.069] [info/server] "[WF-TD2] BEGIN se-teardown-probe-round2"
[13:59:30.069] [info/server] "[WF-TD2] F3 world_watched=true"
[13:59:30.078] [info/server] "[WF-TD2] F4 armed=truetruetrue"
[13:59:30.081] [info/server] "[WF-TD2] F4 destroying-parent-now"
[13:59:30.082] [info/server] "[WF-TD2] F4 parent-destroy-returned"
[13:59:30.082] [info/server] "[WF-TD2] F5 scene_pick=InteractSystem_InteractTagService__ ok=true destroying-now"
[13:59:30.084] [info/server] "[WF-TD2] F5 scene-destroy-returned"
[13:59:30.085] [info/server] "[WF-TD2] SCENE worldChildren=43"
[13:59:30.091] [info/server] "[WF-TD2] ARMED_KEEP truetrue"
[13:59:30.092] [info/server] "[WF-TD2] END armed"
[13:59:30.096] [info/server] "[WF-TD2] DESTROY seq=1 tag=cascade-parent name=WFTD2_CASCADE_PARENT nameOk=true parentIsNil=true parentOk=true"
[13:59:30.099] [info/server] "[WF-TD2] DESTROY seq=2 tag=cascade-childA name=WFTD2_CASCADE_CHILD_A nameOk=true parentIsNil=true parentOk=true"
[13:59:30.101] [info/server] "[WF-TD2] DESTROY seq=3 tag=cascade-childB name=WFTD2_CASCADE_CHILD_B nameOk=true parentIsNil=true parentOk=true"
[13:59:30.105] [info/server] "[WF-TD2] DESTROY seq=4 tag=scene name=InteractSystem_InteractTagService__ nameOk=true parentIsNil=true parentOk=true"
```

client 侧同样 4 条 `DESTROY`、同样 `seq=1..4`、同样顺序；唯一差别是客户端那颗地图 Unit 的 `Name` 读回空串（`F5 scene_pick= ok=true`），说明**客户端的 Unit `Name` 不一定有值**。

关局（`13:59:41.279` 起 `playtest stop, id=484d69c`）之后：`World` 根、`WFTD2_KEEP_1`、`WFTD2_KEEP_2` **全部沉默**。

### round 3 —— 跨 chunk 的阳性对照（会话 `bc8e935`）

```text
[14:00:37.394] [info/server] "[WF-TD3] ARM ok name=WFTD3_LATE"
[14:00:41.836] [info/server] "[WF-TD3] KILL found name=WFTD3_LATE"
[14:00:41.838] [info/server] "[WF-TD3] KILL returned"
[14:00:41.839] [info/server] "[WF-TD3] DESTROY-ACROSS-CHUNKS name=WFTD3_LATE nameOk=true"
[14:00:53.045] [info/client] playtest stop, id=bc8e935
```

连接在注入 chunk 返回后活过了 4.4 秒，并由**另一个 chunk** 的 `Destroy()` 触发。所以 round 1 / 2 的关局沉默不是「注入的连接随 chunk 结束而死」。

---

## 边界（不要外推）

- 跑在**编辑器试玩**里，不是已发布地图。已发布态一局自然结束（结算 / 退出）是否同样沉默，**未证**。
- 「换场景」未取证，且**在本环境不可取证**：`TeleportService.TeleportAsync` 自述「编辑器环境下不会生效」。
- 只测了「关局后引擎是否调用 author 回调」。**没有测**关局时 Lua VM 是否被整体销毁——如果 VM 被销毁，未 dispose 的树随 VM 一起消失，那就不构成泄漏；如果是**多关卡切换**而 VM 存活，才可能出现积累。这一条是本探针最重要的未测边界。
- 上限只到「有没有触发」。回调里可否 `Destroy()` 别的 Unit、可否创建新 Unit，均未测。
