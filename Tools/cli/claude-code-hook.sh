#!/bin/sh
# Claude Code hook → Zenith. Forwards the hook's JSON (stdin) to Zenith, which shows the session
# as a live activity: working, needs you (permission prompts), done. Never blocks Claude Code:
# if Zenith isn't running it exits at once, and it always exits 0.
SOCK="$HOME/Library/Application Support/Zenith/zenith.sock"
[ -S "$SOCK" ] || exit 0
event=$(cat | tr -d '\n\r')
[ -n "$event" ] || exit 0
# The app this session runs in (macOS sets it for processes an app launches), so clicking the
# session in Zenith can bring that app forward. Only bundle-id characters get through.
app=$(printf '%s' "${__CFBundleIdentifier:-}" | tr -cd 'A-Za-z0-9.-')
printf '{"op":"claude","app":"%s","event":%s}\n' "$app" "$event" | nc -U "$SOCK" >/dev/null 2>&1 &
exit 0
