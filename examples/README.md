# examples/ — 蛋仔宿主集成示例

spoke-lua 在蛋仔宿主下的集成范式示例（wayfinder #15，范式决策见
`docs/adr/0004-auto-first-integration-paradigm.md`，最佳实践汇总见
`docs/integration-best-practices.md`）。

## 运行

```sh
./examples/run.sh                  # 跑全部三个场景
lua5.4 examples/eui_hud.lua        # 单独跑（repo 根目录下）
```

`run.sh` 与 `lua tools/cli.lua tests` 会自动定位 Lua 5.4（PATH 优先，其次 brew 的
keg-only 安装 `/opt/homebrew/opt/lua@5.4/bin/lua5.4`）。若直接敲 `lua5.4`
提示找不到命令，说明本机是 keg-only 安装（brew 的 `lua@5.4` 不入 PATH），
请改走 CLI 或使用该绝对路径。

`host_mock.lua` 是本机演示 harness（虚拟时间事件队列 mock 了
`SetTimeOut` / `EVENT.REPEAT_TIMEOUT` / EUI 节点树），**不是库的一部分，
不要搬进宿主**。真实宿主语义依据：`research/host-tick-facts` 分支上的
`docs/research/host-tick-facts.md`（该文档只存在于那个分支，main 分支
不包含）。

## 四个示例

`base_defence/` 是独立的 05_BaseDefence 移植目录（架构对照与运行方式见
`examples/base_defence/README.md`），其余三个是宿主集成范式场景：

- `eui_hud.lua` — **Auto-first**：EUI HUD。State→Effect 同步文本、
  Memo+Phase 低血量警告、Dock 动态 buff 图标、`SpokeRuntime.batch` 合并
  一次事件里的多次状态写入。
- `multiplayer_room.lua` — **Auto-first**：多人 role 房间。Dock 动态玩家
  子 epoch、结构事件（join/leave）走静态 Trigger、Memo 排行榜。
- `frame_pacing.lua` — **Manual recipe**：帧节拍保留场景（高频写入合并）。
  内含可复制的 userland 帧驱动器片段（一个 `REPEAT_TIMEOUT` 驱动多棵
  Manual 树）。
