#!/bin/sh
# Stands in for sketchybar on CI runners: records each command and remembers the
# hidden state, so sketchybar-menubar's confirm-after-set check passes.
state="${RUNNER_TEMP:-/tmp}/fakebar-hidden"
echo "$*" >> "${RUNNER_TEMP:-/tmp}/fakebar.log"
case "$1 $2" in
  "--bar hidden=on") echo on > "$state" ;;
  "--bar hidden=off") echo off > "$state" ;;
  "--query bar") printf '{"hidden": "%s"}\n' "$(cat "$state" 2>/dev/null || echo off)" ;;
esac
