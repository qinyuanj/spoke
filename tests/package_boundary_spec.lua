-- Guard: spoke stays self-contained with zero external dependencies and exposes
-- spoke/init.lua as its standard Lua package entry point.

local CORE = { root = "spoke", prefix = "spoke" }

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

describe("package boundary", function()

  it("discovers core modules under spoke/", function()
    local found = {}
    for _, path in ipairs(list_lua_files(CORE.root)) do
      local normalized = path:gsub("\\", "/"):lower()
      local rel = normalized:match("^.*/" .. CORE.root:lower() .. "/(.+)$")
      if rel then
        found[rel] = true
      end
    end

    assert.is_true(found["init.lua"])
    assert.is_true(found["runtime/epoch.lua"])
    assert.is_true(found["reactive/state.lua"])
  end)

  it("requires nothing outside spoke", function()
    assert.are.same({}, requires_outside(CORE, { CORE.prefix }))
  end)

  it("exposes init.lua as the package facade", function()
    local facade = io.open(CORE.root .. "/init.lua", "r")
    assert.is_truthy(facade, CORE.root .. " must expose init.lua")
    facade:close()
  end)

end)
