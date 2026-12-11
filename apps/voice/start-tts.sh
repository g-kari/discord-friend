#!/bin/bash
set -euo pipefail
node /app/src/deadline.js --check
# Engine query URLs contain text: never export its access log to a logging service.
/opt/voicevox_engine/run --host 127.0.0.1 --disable_mutable_api >/dev/null 2>&1 &
engine_pid=$!
node /app/src/server.js &
api_pid=$!
pids=("$engine_pid" "$api_pid")
# Uvicorn's graceful SIGTERM waits for non-cancellable synthesis. A fixed session deadline
# or adapter timeout must stop the actual CPU work, not wait for it beyond the budget.
trap 'kill -KILL "${pids[@]}" 2>/dev/null || true; wait || true' EXIT TERM INT
node /app/src/deadline.js &
deadline_pid=$!
pids+=("$deadline_pid")
child_status=0
wait -n -p stopped_pid "${pids[@]}" || child_status=$?
# Only a fixed role and numeric exit status leave the container, never child logs or text.
case "${stopped_pid:-}" in
  "$engine_pid") child_role=engine ;;
  "$api_pid") child_role=adapter ;;
  "$deadline_pid") child_role=deadline ;;
  *) child_role=unknown ;;
esac
printf 'voice_tts_child_exit role=%s status=%s\n' "$child_role" "$child_status" >&2
# A stopped child must restart the whole container, not leave a false healthy half-service.
exit 1
