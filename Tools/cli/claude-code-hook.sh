#!/bin/sh
# Claude Code hook → Zenith. Forwards the hook's JSON (stdin) to Zenith, which shows the session
# as a live activity: working, needs you (permission prompts), done. Never blocks Claude Code:
# if Zenith isn't running it exits at once, and it always exits 0.
SOCK="$HOME/Library/Application Support/Zenith/zenith.sock"
[ -S "$SOCK" ] || exit 0
event=$(cat | tr -d '\n\r')
[ -n "$event" ] || exit 0
printf '{"op":"claude","event":%s}\n' "$event" | nc -U "$SOCK" >/dev/null 2>&1 &
exit 0
