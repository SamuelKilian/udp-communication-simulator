#!/bin/bash

set -euo pipefail

# Locate project directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

VENV_PYTHON="$PROJECT_DIR/.venv/bin/python"
CLIENT_FILE="$PROJECT_DIR/client.py"
PID_FILE="$PROJECT_DIR/logs/server.pid"
SERVER_FILE="$PROJECT_DIR/server.py"

echo "================================"
echo " UDP Communication Simulator"
echo " Client Launcher"
echo "================================"

# Check Python environment
if [ ! -x "$VENV_PYTHON" ]; then
    echo "Error: Virtual environment is missing or invalid."
    echo "Run ./scripts/setup.sh first."
    exit 1
fi

# Check client file
if [ ! -f "$CLIENT_FILE" ]; then
    echo "Error: client.py not found."
    exit 1
fi

# Check server PID file
if [ ! -f "$PID_FILE" ]; then
    echo "Error: UDP server is not running."
    echo "Run ./scripts/run_server.sh first."
    exit 1
fi

SERVER_PID="$(cat "$PID_FILE")"

# Validate PID
if [[ ! "$SERVER_PID" =~ ^[0-9]+$ ]]; then
    echo "Error: Invalid server PID."
    exit 1
fi

# Check server process
if ! kill -0 "$SERVER_PID" 2>/dev/null; then
    echo "Error: UDP server process not found."
    exit 1
fi

# Verify process identity
PROCESS_CMD="$(tr '\0' ' ' < "/proc/$SERVER_PID/cmdline")"

if [[ "$PROCESS_CMD" != *"$SERVER_FILE"* ]]; then
    echo "Error: PID does not belong to our UDP server."
    exit 1
fi

# Run UDP client
echo "Starting UDP client..."

if "$VENV_PYTHON" "$CLIENT_FILE"; then
    echo "UDP communication completed successfully."
else
    CLIENT_STATUS=$?
    echo "Error: UDP client failed (exit code: $CLIENT_STATUS)."
    exit "$CLIENT_STATUS"
fi
