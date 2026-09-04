# fix-coverage-arg1

## 背景
`tests/tools/cli_test.lua` 第 88/98 行（`test_script_help_exits_zero`、`test_script_unknown_command_exits_two`）用 `arg[-1]` 拿 Lua 解释器路径。覆盖率档以 `lua -lluacov` 跑套件（见 `tools/packages/coverage/cli.lua` 的 `lua_flags = {"-lluacov"}`），此时 `arg[-1]` 是 `-lluacov` 而非解释器，spawn 的子进程命令变成 `-lluacov tools/cli.lua ...` → shell 报 command not found（退出码 127），覆盖率档 648/650 失败，并挡住 CRAP 档的 fresh coverage。tests 档（不带 `-lluacov`）650/650 通过。

## 同类用法（一并检查是否同因）
- `tools/crap4lua_adapter.lua:36` — `local lua = (arg and arg[-1]) or "lua"`
- `tools/foundation/lua54.lua:77-78` — `if _VERSION == "Lua 5.4" and arg and arg[-1] then return arg[-1]`

## 要求
- 修复解释器探测方式，使裸跑与 `-lluacov` 下都能得到真实可执行的解释器（如 `arg[0]`，必要时回退 `"lua"`）。如需工具链辅助函数，可一并改，但保持改动最小、只动测试/验证工具链相关代码。
- 验证：`lua tools/cli.lua tests` 650/650 通过；`lua tools/cli.lua coverage` 无失败；CRAP 档能拿到 fresh coverage。
- 不要修改 `swarmforge/` 目录下的任何文件（worktree 里该目录的改动是宿主同步覆盖的，与本任务无关）。
