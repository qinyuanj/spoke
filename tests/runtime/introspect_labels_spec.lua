local IntrospectLabels = require("common.packages.spoke.runtime.introspect_labels")

-- A tiny object whose tostring is predictable, so we can assert on whole labels.
local function named_epoch(name)
  local epoch = {}
  setmetatable(epoch, {
    __tostring = function() return name end,
    _default_name = "NamedEpoch",
  })
  return epoch
end

describe("IntrospectLabels", function()

  it("frame_epoch_label_works_without_global_rawequal", function()
    local saved_rawequal = rawequal
    _G.rawequal = nil
    package.loaded["common.packages.spoke.runtime.introspect_labels"] = nil

    local ok, err = pcall(function()
      local Labels = require("common.packages.spoke.runtime.introspect_labels")
      local epoch = named_epoch("E")
      local frames = {
        { epoch = epoch },
        { epoch = named_epoch("Other") },
        { epoch = epoch },
      }

      local label = Labels.frame_epoch_label(epoch, frames)
      assert.are.same(label, "(0,2)-E")
    end)

    _G.rawequal = saved_rawequal
    package.loaded["common.packages.spoke.runtime.introspect_labels"] = nil

    assert.is_true(ok, err)
  end)

end)
