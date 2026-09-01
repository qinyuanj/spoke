#!/usr/bin/env bash
# Dependency-boundary analysis for spoke-lua (arch_view).
#
# Usage:
#   ./run-arch.sh check                              gate: forbidden deps, layers, cycles
#   ./run-arch.sh scan --out tmp/architecture.json   diagnostic scan
#   ./run-arch.sh viewer --out-dir tmp/arch-viewer   diagnostic viewer export
#
# check is the gate; scan and viewer are diagnostics and write under tmp/.
set -euo pipefail
cd "$(dirname "$0")"

. ./scripts/pick-lua.sh
. ./scripts/pick-tools.sh
export_tool_path

exec "$(pick_lua)" tools/arch.lua "$@"
