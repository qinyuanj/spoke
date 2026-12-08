# se-teardown-probe

真机探针：关局时引擎是否逐 Unit 触发 `Destroying`。取证结论见
[`docs/research/se-teardown-probe-evidence.md`](../../docs/research/se-teardown-probe-evidence.md)。

一次性工具，不合并进主干的使用场景；证据笔记在 ticket
[#28](https://github.com/qinyuanj/spoke/issues/28)。

## 文件

| 文件 | 作用 |
|---|---|
| `probe.lua` | round 1：4 个脚本 Unit（含一组父子）+ 2 个地图 Unit + 1 个阳性对照，两端各 7 个连接 |
| `probe2.lua` | round 2：`World` 根节点、显式销毁的级连顺序、地图 Unit 能否接受连接 |
| `probe3_arm.lua` / `probe3_kill.lua` | round 3：跨 chunk 的阳性对照，证明注入的连接不会随 chunk 结束而失效 |
| `run.ps1` | 按轮次驱动 `editor-cli`，并把 marker 行取回来 |

## 跑法（PowerShell 7）

```powershell
# round 1：注入两端，然后由人/脚本关局
.\run.ps1 -Round 1 -Arm
.\run.ps1 -Round 1 -Stop
```

`-Arm` 会启动试玩并注入（会改变编辑器状态，结束时留在试玩中）；
`-Stop` 关局并回读日志。两段必须成对，中间可以留任意时长。

## 判据

- 只看日志行，不看 CLI 返回：`exec` 的 `execution_mode` 是 `async_submit`，
  `success` 只表示已提交。
- 每轮都要有阳性对照（`DESTROY control` 或 `DESTROY-ACROSS-CHUNKS`），
  否则「关局后没有 `DESTROY`」分不清是没触发还是探针坏了。
- 日志最后一行应是引擎自己写的 `playtest stop, id=<session>`，且晚于本轮所有 marker。
