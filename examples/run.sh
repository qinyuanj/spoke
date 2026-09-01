#!/usr/bin/env bash
# Run the host-integration examples with Lua 5.4.
set -euo pipefail
cd "$(dirname "$0")/.."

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

LUA="$(pick_lua)"

for example in eui_hud multiplayer_room frame_pacing; do
  echo "════ examples/$example.lua ════"
  "$LUA" "examples/$example.lua"
  echo
done
