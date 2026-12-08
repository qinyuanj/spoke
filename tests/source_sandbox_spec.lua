-- Guard: the library source must stay loadable in restricted Lua 5.4 hosts
-- where io / os / package / debug are omitted and __gc is forbidden.
-- tests/sandbox/restricted_globals.lua proves the load at run time
-- (`busted --run=sandbox`); this spec proves no source path reaches for those
-- globals, including paths the runtime lane does not execute.

local ROOTS = { "spoke" }

-- Guarded stack probe that degrades to nil when the host omits debug
-- (spoke_error.lua, spoke_exception.lua).
local GUARDED_DEBUG = "type%(%s*debug%s*%)%s*==%s*[\"']table[\"']"

local LIBRARIES = {
  { name = "io", pattern = "%f[%w_]io%s*[%.:]" },
  { name = "os", pattern = "%f[%w_]os%s*[%.:]" },
  { name = "package", pattern = "%f[%w_]package%s*[%.:]" },
  { name = "debug", pattern = "%f[%w_]debug%s*[%.:]", guard = GUARDED_DEBUG },
}

local METATABLE_FIELDS = { "__gc" }

local function list_lua_files(root)
  local sep = package.config:sub(1, 1)
  local cmd = sep == "\\"
    and ('dir /b /s /a-d "' .. root:gsub("/", "\\") .. '"')
    or ('find "' .. root .. '" -type f -name "*.lua"')
  local files = {}
  local pipe = io.popen(cmd)
  if not pipe then
    return files
  end
  for line in pipe:lines() do
    line = line:gsub("\r$", "")
    if line:sub(-4) == ".lua" then
      files[#files + 1] = line
    end
  end
  pipe:close()
  return files
end

local function all_lua_files()
  local files = {}
  for _, root in ipairs(ROOTS) do
    for _, path in ipairs(list_lua_files(root)) do
      files[#files + 1] = path
    end
  end
  return files
end

local function read_file(path)
  local handle = io.open(path, "r")
  assert(handle, "cannot read " .. path)
  local text = handle:read("*a")
  handle:close()
  return text
end

local function code_lines(path)
  local lines = {}
  local number = 0
  for line in (read_file(path) .. "\n"):gmatch("([^\n]*)\n") do
    number = number + 1
    if line:gsub("^%s+", ""):sub(1, 2) ~= "--" then
      lines[number] = line
    end
  end
  return lines
end

local function scan(rules, allow)
  local offenders = {}
  for _, path in ipairs(all_lua_files()) do
    for number, line in pairs(code_lines(path)) do
      for _, rule in ipairs(rules) do
        if line:find(rule.pattern) then
          local tolerated = rule.guard and allow and allow(line, rule) or false
          if not tolerated then
            offenders[#offenders + 1] = path .. ":" .. number .. " -> " .. rule.name
          end
        end
      end
    end
  end
  table.sort(offenders)
  return offenders
end

describe("restricted sandbox source rules", function()

  it("discovers core modules under spoke/", function()
    local found = {}
    for _, path in ipairs(all_lua_files()) do
      local normalized = path:gsub("\\", "/"):lower()
      for _, root in ipairs(ROOTS) do
        local rel = normalized:match("^.*/" .. root:lower() .. "/(.+)$")
        if rel then
          found[root .. "/" .. rel] = true
        end
      end
    end
    assert.is_true(found["spoke/init.lua"])
    assert.is_true(found["spoke/runtime/epoch.lua"])
    assert.is_true(found["spoke/reactive/state.lua"])
  end)

  it("never touches io, os, package, or unguarded debug", function()
    local offenders = scan(LIBRARIES, function(line, rule)
      return rule.name == "debug" and line:find(GUARDED_DEBUG) ~= nil
    end)
    assert.are.same({}, offenders)
  end)

  it("never asks setmetatable for __gc", function()
    local rules = {}
    for _, field in ipairs(METATABLE_FIELDS) do
      rules[#rules + 1] = { name = field, pattern = field }
    end
    assert.are.same({}, scan(rules))
  end)

end)
