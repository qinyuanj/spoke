-- Sanity spec: proves the runner link works (Lua 5.4 + busted).

describe("Sanity", function()

  it("lua_version", function()
    assert.are.same(_VERSION, "Lua 5.4")
  end)

  it("bitops", function()
    -- The port relies on Lua 5.4 integer bit operations (tree coordinates).
    assert.are.same((0x12 << 8) | 0x34, 0x1234)
    assert.are.same(math.type(1 << 3), "integer")
  end)

end)
