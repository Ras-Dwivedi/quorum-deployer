#!/bin/bash
# Gracefully stop all running Tessera processes.

set -e

PIDS=$(pgrep -f 'tessera' || true)

if [[ -z "$PIDS" ]]; then
    echo "No tessera processes found."
    exit 0
fi

echo "Sending SIGTERM to tessera PIDs: $PIDS"
kill -15 $PIDS

# Give processes up to 10 s to shut down cleanly
for i in $(seq 1 10); do
    REMAINING=$(pgrep -f 'tessera' || true)
    if [[ -z "$REMAINING" ]]; then
        echo "All tessera processes stopped cleanly."
        exit 0
    fi
    sleep 1
done

# Force-kill anything still alive
REMAINING=$(pgrep -f 'tessera' || true)
if [[ -n "$REMAINING" ]]; then
    echo "Force-killing remaining tessera PIDs: $REMAINING"
    kill -9 $REMAINING
fi

echo "Done."