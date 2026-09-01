#!/usr/bin/env bash
# Normal acceptance run for spoke-lua:
#   features/*.feature -> gherkin-parser -> JSON IR
#                      -> acceptance-entrypoint-generator -> generated tests
#                      -> generated tests run against the project
#
# Usage:
#   ./run-acceptance.sh                  run every feature
#   ./run-acceptance.sh reactive_core    run one feature by file stem
set -euo pipefail
cd "$(dirname "$0")"

. ./scripts/pick-lua.sh
LUA="$(pick_lua)"

if ! command -v gherkin-parser >/dev/null 2>&1; then
  echo "error: gherkin-parser not on PATH; install the APS tool with 'swarm_tool.sh ensure gherkin-parser'" >&2
  exit 1
fi

IR_DIR=tmp/acceptance/ir
GENERATED_DIR=acceptance/generated

rm -rf "$IR_DIR" "$GENERATED_DIR"
mkdir -p "$IR_DIR"

shopt -s nullglob
if [ "$#" -gt 0 ]; then
  features=("features/$1.feature")
else
  features=(features/*.feature)
fi

if [ "${#features[@]}" -eq 0 ]; then
  echo "error: no feature files found under features/" >&2
  exit 1
fi

for feature in "${features[@]}"; do
  if [ ! -f "$feature" ]; then
    echo "error: no such feature file: $feature" >&2
    exit 1
  fi
  stem="$(basename "$feature" .feature)"
  gherkin-parser "$feature" "$IR_DIR/$stem.json"
  ./acceptance-entrypoint-generator "$IR_DIR/$stem.json" "$GENERATED_DIR"
done

exec "$LUA" acceptance/main.lua run "$GENERATED_DIR"
