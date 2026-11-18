# 测试与验证参考

现行环境依据：`README.md`、`AGENTS.md`、ADR 0010。历史 ADR 中 `.toolcache` 或旧路径只保留决策历史，不作为当前命令。

## 测试组织

- 使用机器全局 LuaRocks 安装的 Lua 5.4 + busted，从仓库根运行。
- `.busted` 是唯一 runner 配置；spec 用仓库根相对的完整 `common.packages.spoke.*` require。
- 测试文件镜像源码：`runtime/foo.lua` 对应 `tests/runtime/foo_spec.lua`，`reactive/` 同理。
- 使用 `describe` / `it` 与 busted assertions。核心测试不依赖蛋仔全局，也不要求上游 C# 项目在运行时可得。
- 包边界由 `tests/package_boundary_spec.lua` 守护：包内只 require 本包固定前缀，不引入 `init.lua` 折叠入口。

## 从行为清单到测试

优先记录事件日志并精确比较顺序。至少覆盖任务触及的以下维度：

| 维度 | 典型断言 |
| --- | --- |
| 生命周期 | Init 是否同步、首 Tick 是否排队、重跑前是否逆序 cleanup |
| 调度 | 多个请求是否合并、最小坐标是否先执行、Manual 单步与 flush 是否不同 |
| 重入 | Trigger 是否 FIFO、Manual flush 是否拒绝重入、detach/dispose 是否延迟到 frame 结束 |
| 依赖 | 静态/动态订阅、槽位换绑、stale 抑制、重复读取、异常后的 finally |
| 错误 | fault 是否传播并停树、subscriber/cleanup 错误是否隔离 |
| 边界 | 深度/宽度 fallback、Dock churn/reindex、nil/empty/missing key、相等值通知抑制 |
| 部分状态 | 新增集合级操作时，除满载集合外还要钉住“元素被删过之后”的集合：先 call/drop 再整体清理、槽位表留空洞、中途重挂同一 key。遍历槽位的代码必须跳过死槽位，这类断言才逼得出来。 |

移植测试时保留上游测试的可观察意图，把 C# 类型和 API 表面转换为本仓契约。不要为了让实现容易而删掉困难边界。

新用例先见到红：撤掉实现、或把断言写反，确认它确实失败，再让它转绿。一个从未失败过的新用例证明不了任何东西，而“测试通过”正是交付说明里最容易被读者信任、也最容易被自己骗过去的一句话。

## 命令

快速迭代可只跑相关 spec，例如：

```powershell
busted tests\reactive\effect_spec.lua
```

每次完成前必须全量验证：

```powershell
busted
```

只有实际输出 `0 failures / 0 errors` 才能报告通过。需要覆盖率数据时运行：

```powershell
busted --coverage
```

它生成 git-ignored 的 `luacov.stats.out`。CRAP、变异和重复结构由 dsh-uml-viewer 按提交的 `uml-quality.json` 执行；会话提供对应工具时使用 `uml_crap`、`uml_mutate`、`uml_dry`，不要恢复已删除的仓内工具链。变异幸存者是待分析报告，不应单独冒充单元测试失败。

## 收尾证据

交付说明列出实际运行的命令与结果。若只跑了定向 spec，或环境缺少 Lua/busted，明确标注全量验证仍未完成。公共 API、验收语义或有意的上游偏离发生变化时，同时更新 `docs/spec.md`、`CONTEXT.md` 或新 ADR 中合适的载体。
