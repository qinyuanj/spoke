-- LuaRocks tool tree on package.path / LUA_PATH.
-- Override the tree location with SPOKE_LUA_TOOLS.

local shell = require("foundation.shell")

local M = {}

local function getenv_or(name, fallback)
  local value = os.getenv(name)
  if value == nil or value == "" then
    return fallback
  end
  return value
end

function M.tree()
  return getenv_or("SPOKE_LUA_TOOLS", ".toolcache/luarocks")
end

local function lua_path(tree)
  return table.concat({
    tree .. "/share/lua/5.4/?.lua",
    tree .. "/share/lua/5.4/?/init.lua",
    "./?.lua",
    "./?/init.lua",
    "./tools/?.lua",
    "./tests/vendor/?.lua",
    "",
    "",
  }, ";")
end

local function lua_cpath(tree)
  return tree .. "/lib/lua/5.4/?.so;;"
end

local function tree_exists(tree)
  local ok, kind, code = os.execute("test -d " .. shell.quote(tree))
  return shell.exit_code(ok, kind, code) == 0
end

function M.ensure()
  local tree = M.tree()
  if not tree_exists(tree) then
    return nil, "error: Lua tool tree not found at " .. tree .. "; see docs/toolchain.md"
  end
  return tree
end

-- Env assignments for a subprocess that must see the same tree.
function M.env_assigns()
  local tree, err = M.ensure()
  if not tree then
    return nil, err
  end
  return {
    LUA_PATH = lua_path(tree),
    LUA_CPATH = lua_cpath(tree),
  }
end

return M
