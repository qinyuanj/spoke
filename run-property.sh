#!/usr/bin/env bash
# Run the spoke-lua property-test lane with Lua 5.4.
#
# Usage:
#   ./run-property.sh                     run all property tests
#   SPOKE_PROPERTY_SEED=42 ./run-property.sh    replay a known seed
#   SPOKE_PROPERTY_CASES=500 ./run-property.sh  more cases per property
#
# Properties live under tests/property/**/*_property.lua and are deliberately
# outside tests/run.lua's *_test.lua discovery.
set -euo pipefail
cd "$(dirname "$0")"

. ./scripts/pick-lua.sh

exec "$(pick_lua)" tests/property/run.lua "$@"
