-- Guard: the spoke package must be loadable on its own.
-- Every require inside common/packages/spoke/ has to stay inside the package
-- (ADR 0009): a library that reaches out to consumer modules cannot be dropped
-- into a consumer's common/packages/ tree. The facade must be api.lua, not
-- init.lua, so loading never depends on directory folding in the host.

local ROOT = "common/packages/spoke"
local PREFIX = "common.packages.spoke"

local function list_lua_files()
  local sep = package.config:sub(1, 1)
  local cmd = sep == "\\"
    and ('dir /b /s /a-d "' .. ROOT:gsub("/", "\\") .. '"')
    or ('find "' .. ROOT .. '" -type f -name "*.lua"')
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

local function required_names(source)
  local names = {}
  for line in source:gmatch("[^\n]+") do
    if not line:match("^%s*%-%-") then
      for name in line:gmatch("require%s*%(?%s*[\"']([%w%._%-]+)[\"']") do
        names[#names + 1] = name
      end
    end
  end
  return names
end

describe("package boundary", function()
  it("discovers the package modules", function()
    assert.is_true(#list_lua_files() > 20)
  end)

  it("requires nothing outside common.packages.spoke", function()
    local offenders = {}
    for _, path in ipairs(list_lua_files()) do
      for _, name in ipairs(required_names(read_file(path))) do
        if name ~= PREFIX and name:sub(1, #PREFIX + 1) ~= PREFIX .. "." then
          offenders[#offenders + 1] = path .. " -> " .. name
        end
      end
    end
    assert.are.same({}, offenders)
  end)

  it("exposes the facade as api.lua and has no init.lua", function()
    local facade = io.open(ROOT .. "/api.lua", "r")
    assert.is_truthy(facade)
    facade:close()

    local folding = io.open(ROOT .. "/init.lua", "r")
    if folding then
      folding:close()
    end
    assert.is_nil(folding)
  end)
end)
