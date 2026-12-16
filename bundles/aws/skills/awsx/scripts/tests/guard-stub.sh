#!/usr/bin/env bash
# Fake guard hook for the `awsx classify` tests: reads the hook input on stdin, appends it to
# $GUARD_STUB_LOG (one JSON line) so run.sh can check the envelope, and answers by the
# command's first word. It never runs the command (nor does awsx: run.sh proves both).
#
#   allow-me … -> allow          ask-me … -> ask           deny-me … -> deny
#   note-me …  -> pass, with a note on stderr              junk-me … -> output that is not JSON
#   fail-me …  -> exit 3         slow-me … -> sleeps past AWSX_TIMEOUT
#   unknown-me … -> a decision the guard never emits       anything else -> pass (no output)
set -u
input=$(cat)
[ -n "${GUARD_STUB_LOG:-}" ] && printf '%s\n' "$input" >> "$GUARD_STUB_LOG"
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // ""')
sub=$(printf '%s' "$input" | jq -r 'if (.agent_id // "") == "" then "main" else "subagent" end')
say() { jq -cn --arg d "$1" --arg r "$2" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'; }
case "$cmd" in
  allow-me*) say allow "stub: allowed ($sub)" ;;
  ask-me*) say ask "stub: asks ($sub)" ;;
  deny-me*) say deny "stub: denied ($sub)" ;;
  note-me*) echo "guard-bash: stub note" >&2 ;;
  junk-me*) echo "not json" ;;
  fail-me*) echo "stub failure" >&2; exit 3 ;;
  slow-me*) exec sleep 5 ;;
  unknown-me*) say maybe "stub: unknown" ;;
esac
exit 0
