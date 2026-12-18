-- Guard: the library source must stay loadable in the SE sandbox.
-- docs/research/eggy-u5-lua-runtime.md records what the host keeps: io / os /
-- package / debug are removed, setmetatable refuses __gc, and require
-- only reaches the script project. tests/sandbox/restricted_globals.lua proves the
-- load at run time (`busted --run=sandbox`); this spec proves no source path
-- reaches for what the host removes, including paths the lane never executes.
--
-- Both packages ship into a consumer's project tree, so both are scanned: the core
-- package and the SE host package (ADR 0012). The sandbox lane still cold-loads the
-- core only; the host package is proved host-global-free in the default lane
-- (tests/host/spoke_eggy_spec.lua), which is where its fake Unit lives.

local ROOTS = { "common/packages/spoke", "common/packages/spoke_eggy" }

local LIBRARIES = {
  { name = "io", pattern = "%f[%w_]io%s*[%.:]" },
  { name = "os", pattern = "%f[%w_]os%s*[%.:]" },
  { name = "package", pattern = "%f[%w_]package%s*[%.:]" },
  { name = "debug", pattern = "%f[%w_]debug%s*[%.:]" },
  { name = "_G", pattern = "%f[%w_]_G%f[^%w_]" },
  { name = "rawget", pattern = "%f[%w_]rawget%s*%(" },
  { name = "rawset", pattern = "%f[%w_]rawset%s*%(" },
  { name = "rawequal", pattern = "%f[%w_]rawequal%s*%(" },
  { name = "table.pack", pattern = "%f[%w_]table%.pack%s*%(" },
  { name = "_ENV[io]", pattern = "%f[%w_]_ENV%s*%[%s*[\"']io[\"']%s*%]" },
  { name = "_ENV[os]", pattern = "%f[%w_]_ENV%s*%[%s*[\"']os[\"']%s*%]" },
  { name = "_ENV[package]", pattern = "%f[%w_]_ENV%s*%[%s*[\"']package[\"']%s*%]" },
  { name = "_ENV.debug", pattern = "%f[%w_]_ENV%s*%.%s*debug%f[^%w_]" },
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

-- Comment lines talk about the sandbox in prose; only executable lines are scanned.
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

describe("SE sandbox source rules", function()

  it("discovers both packages", function()
    local found = {}
    for _, path in ipairs(all_lua_files()) do
      local normalized = path:gsub("\\", "/"):lower()
      for _, root in ipairs(ROOTS) do
        local marker = "/" .. root:lower() .. "/"
        local at = normalized:find(marker, 1, true)
        if at then
          found[root .. "/" .. normalized:sub(at + marker:len())] = true
        end
      end
    end
    assert.is_true(found["common/packages/spoke/api.lua"])
    assert.is_true(found["common/packages/spoke/runtime/epoch.lua"])
    assert.is_true(found["common/packages/spoke/reactive/state.lua"])
    assert.is_true(found["common/packages/spoke_eggy/api.lua"])
  end)

  it("never touches a library the host removes", function()
    local offenders = scan(LIBRARIES)
    assert.are.same({}, offenders)
  end)

  it("only probes _ENV[\"debug\"] behind a table type guard for traceback", function()
    local offenders = {}
    for _, path in ipairs(all_lua_files()) do
      local lines = code_lines(path)
      for number, line in pairs(lines) do
        if line:find("%f[%w_]_ENV%s*%[%s*[\"']debug[\"']%s*%]") then
          local var = line:match("^%s*local%s+([%w_]+)%s*=%s*_ENV%s*%[%s*[\"']debug[\"']%s*%]%s*$")
          local next_line = lines[number + 1]
          local guarded = var ~= nil and next_line ~= nil
            and next_line:find("type%(%s*" .. var .. "%s*%)%s*==%s*[\"']table[\"']") ~= nil
            and next_line:find("%f[%w_]" .. var .. "%.traceback%f[^%w_]") ~= nil
          if not guarded then
            offenders[#offenders + 1] = path .. ":" .. number .. " -> unguarded _ENV[debug]"
          end
        end
      end
    end
    table.sort(offenders)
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
