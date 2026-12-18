-- Guard: the two packages stay loadable on their own, and the dependency between
-- them only ever points one way.
--
-- Every require inside common/packages/spoke/ has to stay inside the core package
-- (ADR 0009): a library that reaches out to consumer modules cannot be dropped
-- into a consumer's common/packages/ tree. The facade must be api.lua, not
-- init.lua, so loading never depends on directory folding in the host.
--
-- The host package is the one consumer the core must not depend on (ADR 0012):
-- common/packages/spoke_eggy/ may require the core and itself; the core may name
-- it nowhere. Both directions are asserted here, because the half nobody writes
-- code into is exactly the half that rots.

local CORE = { root = "common/packages/spoke", prefix = "common.packages.spoke" }
local HOST = { root = "common/packages/spoke_eggy", prefix = "common.packages.spoke_eggy" }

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

local function read_file(path)
  local handle = io.open(path, "r")
  assert(handle, "cannot read " .. path)
  local text = handle:read("*a")
  handle:close()
  return text
end

-- Comment lines talk about the packages in prose; only executable lines are scanned.
local function code_lines(source)
  local lines = {}
  local number = 0
  for line in (source .. "\n"):gmatch("([^\n]*)\n") do
    number = number + 1
    if line:gsub("^%s+", ""):sub(1, 2) ~= "--" then
      lines[number] = line
    end
  end
  return lines
end

local function required_names(source)
  local names = {}
  for line in source:gmatch("[^\n]+") do
    if not line:match("^%s*%-%-") then
      for name in line:gmatch("%f[%w_]require%s*%(?%s*[\"']([%w%._%-]+)[\"']") do
        names[#names + 1] = name
      end
      for name in line:gmatch("%f[%w_]lazy_require%s*%(?%s*[\"']([%w%._%-]+)[\"']") do
        names[#names + 1] = name
      end
    end
  end
  return names
end

local function unexpected_require_aliases(pkg)
  local offenders = {}
  for _, path in ipairs(list_lua_files(pkg.root)) do
    for number, line in pairs(code_lines(read_file(path))) do
      if line:find("=%s*require%f[^%w_]") and not line:find("=%s*require%s*[(\"'%[]") then
        if not line:match("^%s+local%s+lazy_require%s*=%s*require%s*$") then
          offenders[#offenders + 1] = path .. ":" .. number
        end
      end
    end
  end
  table.sort(offenders)
  return offenders
end

local function within(name, prefix)
  return name == prefix or name:sub(1, #prefix + 1) == prefix .. "."
end

local function requires_outside(pkg, allowed)
  local offenders = {}
  for _, path in ipairs(list_lua_files(pkg.root)) do
    for _, name in ipairs(required_names(read_file(path))) do
      local permitted = false
      for _, prefix in ipairs(allowed) do
        if within(name, prefix) then
          permitted = true
        end
      end
      if not permitted then
        offenders[#offenders + 1] = path .. " -> " .. name
      end
    end
  end
  table.sort(offenders)
  return offenders
end

local function mentions(pkg, needle)
  local offenders = {}
  for _, path in ipairs(list_lua_files(pkg.root)) do
    for number, line in pairs(code_lines(read_file(path))) do
      if line:find(needle, 1, true) then
        offenders[#offenders + 1] = path .. ":" .. number
      end
    end
  end
  table.sort(offenders)
  return offenders
end

local function exposes_facade(pkg)
  local facade = io.open(pkg.root .. "/api.lua", "r")
  assert(facade, pkg.root .. " must expose api.lua")
  facade:close()

  local folding = io.open(pkg.root .. "/init.lua", "r")
  if folding then
    folding:close()
  end
  return folding == nil
end

describe("package boundary", function()

  it("discovers both packages", function()
    local function discovered(root)
      local found = {}
      for _, path in ipairs(list_lua_files(root)) do
        local normalized = path:gsub("\\", "/"):lower()
        local marker = "/" .. root:lower() .. "/"
        local at = normalized:find(marker, 1, true)
        if at then
          found[normalized:sub(at + marker:len())] = true
        end
      end
      return found
    end

    local core = discovered(CORE.root)
    assert.is_true(core["api.lua"])
    assert.is_true(core["runtime/epoch.lua"])
    assert.is_true(core["reactive/state.lua"])
    assert.is_true(discovered(HOST.root)["api.lua"])
  end)

  it("the core requires nothing outside common.packages.spoke", function()
    assert.are.same({}, requires_outside(CORE, { CORE.prefix }))
  end)

  it("the core names the host package nowhere", function()
    assert.are.same({}, mentions(CORE, "spoke_eggy"))
  end)

  it("the host requires only the core and itself", function()
    assert.are.same({}, requires_outside(HOST, { CORE.prefix, HOST.prefix }))
  end)

  it("both packages expose api.lua and fold through no init.lua", function()
    assert.is_true(exposes_facade(CORE))
    assert.is_true(exposes_facade(HOST))
  end)

  it("only aliases require as a function-local lazy_require so static scans cover every target", function()
    assert.are.same({}, unexpected_require_aliases(CORE))
    assert.are.same({}, unexpected_require_aliases(HOST))
  end)

end)
