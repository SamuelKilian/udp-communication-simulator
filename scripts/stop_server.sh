#!/bin/bash

set -euo pipefail

# Locate project directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

PID_FILE="$PROJECT_DIR/logs/server.pid"
SERVER_FILE="$PROJECT_DIR/server.py"

echo "================================"
echo " UDP Communication Simulator"
echo " Server Stop"
echo "================================"

# Check PID file
if [ ! -f "$PID_FILE" ]; then
    echo "No PID file found. Server may not be running."
    exit 1
fi

SERVER_PID="$(cat "$PID_FILE")"

# Validate PID format
if [[ ! "$SERVER_PID" =~ ^[0-9]+$ ]]; then
    echo "Error: Invalid PID file."
    exit 1
fi

# Check whether the process exists
if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "Server is not running. Removing stale PID file."
    rm -f "$PID_FILE"
    exit 0
fi

# Verify process identity
PROCESS_CMD="$(tr '\0' ' ' < "/proc/$SERVER_PID/cmdline")"

if [[ "$PROCESS_CMD" != *"$SERVER_FILE"* ]]; then
    echo "Error: PID does not belong to our UDP server."
    echo "Refusing to terminate an unrelated process."
    exit 1
fi

# Send SIGTERM
echo "Stopping UDP server (PID: $SERVER_PID)..."

kill -TERM "$SERVER_PID"

# Wait for process termination
for ((i = 0; i < 5; i++)); do
    if ! kill -0 "$SERVER_PID" 2>/dev/null; then
        rm -f "$PID_FILE"
        echo "Server stopped successfully."
        exit 0
    fi

    sleep 1
done

echo "Error: Server did not stop within 5 seconds."
exit 1
