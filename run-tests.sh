#!/usr/bin/env bash
# Run the spoke-lua test suite with Lua 5.4.
#
# Usage:
#   ./run-tests.sh          run all tests (core + examples)
#   ./run-tests.sh core     run only core tests (runtime + reactive)
#   ./run-tests.sh examples run only example tests (tests/examples/)
set -euo pipefail
cd "$(dirname "$0")"

# Locate a Lua 5.4 interpreter: PATH candidates first (verified by version),
# then brew's keg-only lua@5.4.
pick_lua() {
  local cand
  for cand in lua5.4 lua-5.4 lua; do
    if command -v "$cand" >/dev/null 2>&1 \
       && "$cand" -e 'assert(_VERSION == "Lua 5.4")' 2>/dev/null; then
      command -v "$cand"
      return 0
    fi
  done
  local keg
  for keg in /opt/homebrew/opt/lua@5.4/bin/lua5.4 /usr/local/opt/lua@5.4/bin/lua5.4; do
    if [ -x "$keg" ]; then
      echo "$keg"
      return 0
    fi
  done
  echo "error: no Lua 5.4 interpreter found (brew install lua@5.4)" >&2
  return 1
}

exec "$(pick_lua)" tests/run.lua "$@"
