#!/bin/bash
# Stress the switch lock's mutual exclusion outside bats.
# Usage: test/manual/lock-stress.sh [rounds] [procs] [script]
# Each round starts <procs> processes that acquire the lock, mark a shared
# "holder" dir, sleep briefly, unmark, release and exit. Two processes inside
# the critical section at once is a violation. To widen the race window, pass
# a copy of ccswitch.sh with a `sleep 0.05` after the pid-file read in
# acquire_switch_lock (before the fix this violated every round).
set -u
rounds="${1:-30}"; procs="${2:-12}"
script="${3:-$(cd "$(dirname "$0")/../.." && pwd)/ccswitch.sh}"
HOME=$(mktemp -d); export HOME
trap 'rm -rf "$HOME"' EXIT
viol=0
for _ in $(seq 1 "$rounds"); do
  rm -f "$HOME/viol"
  for _ in $(seq 1 "$procs"); do
    bash -c '
      set +e; source "$1" 2>/dev/null; set +e
      acquire_switch_lock 20 || exit 0
      mkdir "$HOME/holder" 2>/dev/null || echo x >> "$HOME/viol"
      sleep "0.0$((RANDOM % 5))"
      rmdir "$HOME/holder" 2>/dev/null
      release_switch_lock
    ' _ "$script" &
  done
  wait
  [[ -f "$HOME/viol" ]] && viol=$((viol + 1))
done
echo "rounds with a mutual-exclusion violation: $viol/$rounds"
[[ "$viol" -eq 0 ]]
