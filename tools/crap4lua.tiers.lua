-- Coverage tiers for `lua tools/cli.lua crap summary --gate`.
--
-- threshold is the minimum line coverage for the tier; --gate fails when a
-- tier misses its goal or when any function's CRAP exceeds --gate-threshold.
-- The reactive/runtime core is the behavior the port exists to preserve, so it
-- carries the highest goal.
return {
  tiers = {
    {
      name = "reactive",
      includes = { "src/spoke/reactive/" },
      threshold = 0.95,
    },
    {
      name = "runtime",
      includes = { "src/spoke/runtime/", "src/spoke/init.lua" },
      threshold = 0.90,
    },
    {
      name = "acceptance",
      includes = { "acceptance/" },
      threshold = 0.90,
    },
  },
}
