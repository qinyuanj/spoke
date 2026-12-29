local assert = require("luassert")

local BuilderSealing = {}

BuilderSealing.SEALED_TEXT = "sealed for further changes"

function BuilderSealing.assert_sealed(fn)
  local ok, err = pcall(fn)
  assert.is_false(ok)
  assert.is_truthy(tostring(err):find(BuilderSealing.SEALED_TEXT, 1, true), tostring(err))
end

return BuilderSealing
