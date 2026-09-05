-- Repository-distribution step handlers for the acceptance4lua protocol.

local M = {}

-- os.rename(path, path) is a no-op that reports existence for both files and
-- directories; io.open alone would misreport directories as absent.
local function path_exists(path)
  return os.rename(path, path) ~= nil
end

local function register()
  local repository_is_a_library = function(world)
    world.repository = "library"
  end

  local path_does_not_exist = function(world, _, _, resolved_text)
    assert(world.repository == "library", "the repository is not in library mode")
    local removed = resolved_text:match("^the path (%S+) does not exist$")
    assert(removed ~= nil, "cannot parse path step from: " .. resolved_text)
    assert(not path_exists(removed),
      string.format("expected the path %s to not exist", removed))
  end

  local removed_path_is = function(_, example, _, resolved_text)
    local expected = resolved_text:match("^the removed path is (%S+)$")
    assert(expected ~= nil, "cannot parse removed path step from: " .. resolved_text)
    assert(example.removed_path == expected,
      string.format("expected removed path %s but saw %s", expected, tostring(example.removed_path)))
  end

  local load_library_facade = function(world)
    world.facade = require("src.spoke")
  end

  local src_spoke_loaded = function(world)
    assert(world.facade ~= nil, "the library facade has not been loaded")
  end

  return {
    ["the repository is distributed as a library"] = repository_is_a_library,
    ["the path <removed_path> does not exist"] = path_does_not_exist,
    ["the removed path is <expected_removed_path>"] = removed_path_is,
    ["the library facade is loaded"] = load_library_facade,
    ["src.spoke is loaded"] = src_spoke_loaded,
  }
end

function M.handlers()
  return register()
end

return M
