#!/usr/bin/env bash
# CRAP hotspot analysis for spoke-lua (crap4lua).
#
# Usage:
#   ./run-crap.sh report --out tmp/crap_report.json   collect coverage + score
#   ./run-crap.sh summary --in-json tmp/crap_report.json --gate
#
# report re-runs the suite under LuaCov first: CRAP scores without fresh
# coverage are invalid.
set -euo pipefail
cd "$(dirname "$0")"

. ./scripts/pick-lua.sh
. ./scripts/pick-tools.sh
export_tool_path

exec "$(pick_lua)" tools/crap.lua "$@"
