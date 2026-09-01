#!/usr/bin/env bash
# Run the spoke-lua test suite under LuaCov and write a coverage report.
#
# Usage:
#   ./run-coverage.sh          coverage for all tests
#   ./run-coverage.sh core     coverage for core tests only
#
# Reads .luacov, leaves tmp/coverage/luacov.stats.out and
# tmp/coverage/luacov.report.out. crap4lua consumes the report, so this runs
# before ./run-crap.sh.
set -euo pipefail
cd "$(dirname "$0")"

. ./scripts/pick-lua.sh
. ./scripts/pick-tools.sh
export_tool_path
LUA="$(pick_lua)"

mkdir -p tmp/coverage
rm -f tmp/coverage/luacov.stats.out tmp/coverage/luacov.report.out

"$LUA" -lluacov tests/run.lua "$@"
"$LUA" -e 'local r = require("luacov.runner"); r.run_report(r.load_config(".luacov"))'

echo "coverage report: tmp/coverage/luacov.report.out"
