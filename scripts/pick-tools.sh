#!/usr/bin/env bash
# Locate the LuaRocks tree holding the analysis toolchain (luacov, luacheck,
# crap4lua, dry4lua, mutate4lua, arch_view) and put it on the Lua search path.
#
# Sourced by run-coverage.sh and the tools/ entrypoints.
#
# Override the location with SPOKE_LUA_TOOLS; the default is the per-worktree
# tree created by the toolchain install (see docs/toolchain.md).
tools_tree() {
  echo "${SPOKE_LUA_TOOLS:-$PWD/.toolcache/luarocks}"
}

export_tool_path() {
  local tree
  tree="$(tools_tree)"
  if [ ! -d "$tree" ]; then
    echo "error: Lua tool tree not found at $tree; see docs/toolchain.md" >&2
    return 1
  fi
  export LUA_PATH="$tree/share/lua/5.4/?.lua;$tree/share/lua/5.4/?/init.lua;./?.lua;./?/init.lua;./tests/vendor/?.lua;;"
  export LUA_CPATH="$tree/lib/lua/5.4/?.so;;"
}
