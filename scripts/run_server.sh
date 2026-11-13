#!/bin/bash

set -euo pipefail

# Locate project directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

VENV_PYTHON="$PROJECT_DIR/.venv/bin/python"
SERVER_FILE="$PROJECT_DIR/server.py"

LOG_DIR="$PROJECT_DIR/logs"
LOG_FILE="$LOG_DIR/server.log"
PID_FILE="$LOG_DIR/server.pid"

echo "================================"
echo " UDP Communication Simulator"
echo " Server Launcher"
echo "================================"

# Check prerequisites
if [ ! -x "$VENV_PYTHON" ]; then
    echo "Error: Virtual environment not found or invalid."
    echo "Run ./scripts/setup.sh first."
    exit 1
fi

if [ ! -f "$SERVER_FILE" ]; then
    echo "Error: server.py not found."
    exit 1
fi

# Create log directory
mkdir -p "$LOG_DIR"

# Check whether the server is already running
if [ -f "$PID_FILE" ]; then
    OLD_PID="$(cat "$PID_FILE")"

    if kill -0 "$OLD_PID" 2>/dev/null; then
        echo "Server is already running."
        echo "PID: $OLD_PID"
        exit 0
    else
        echo "Removing stale PID file..."
        rm -f "$PID_FILE"
    fi
fi

# Start server in background
echo "Starting UDP server..."

nohup "$VENV_PYTHON" -u "$SERVER_FILE" \
    >> "$LOG_FILE" 2>&1 &

SERVER_PID=$!

echo "$SERVER_PID" > "$PID_FILE"

# Verify process startup
sleep 1

if kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "Server started successfully!"
    echo "PID: $SERVER_PID"
    echo "Log: $LOG_FILE"
else
    echo "Error: Server failed to start."
    rm -f "$PID_FILE"
    tail -n 20 "$LOG_FILE"
    exit 1
fi
