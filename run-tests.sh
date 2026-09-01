#!/usr/bin/env bash
# Run the spoke-lua test suite with Lua 5.4.
#
# Usage:
#   ./run-tests.sh          run all tests (core + examples)
#   ./run-tests.sh core     run only core tests (runtime + reactive + acceptance)
#   ./run-tests.sh examples run only example tests (tests/examples/)
set -euo pipefail
cd "$(dirname "$0")"

. ./scripts/pick-lua.sh

exec "$(pick_lua)" tests/run.lua "$@"
