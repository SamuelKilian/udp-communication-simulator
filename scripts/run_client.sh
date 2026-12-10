#!/bin/bash

set -euo pipefail

# Locate project directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

PROCESS_UTILS_FILE="$SCRIPT_DIR/process_utils.sh"

if [ ! -r "$PROCESS_UTILS_FILE" ]; then
    echo "Error: Process utilities not found or unreadable: $PROCESS_UTILS_FILE"
    exit 1
fi

source "$PROCESS_UTILS_FILE"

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
if [ ! -e "$PID_FILE" ] && [ ! -L "$PID_FILE" ]; then
    echo "Error: UDP server is not running."
    echo "Run ./scripts/run_server.sh first."
    exit 1
fi

if process_utils_read_pid_file "$PID_FILE"; then
    :
else
    PID_FILE_STATUS=$?
    if [ "$PID_FILE_STATUS" -eq 2 ]; then
        echo "Error: Invalid server PID file."
    else
        echo "Error: Server PID file is unreadable."
    fi
    exit 1
fi

SERVER_PID="$PROCESS_UTILS_PID"
SERVER_START_TIME="$PROCESS_UTILS_START_TIME"

if process_utils_is_server \
    "$SERVER_PID" \
    "$SERVER_START_TIME" \
    "$VENV_PYTHON" \
    "$SERVER_FILE"; then
    :
else
    SERVER_CHECK_STATUS=$?
    if [ "$SERVER_CHECK_STATUS" -eq 2 ]; then
        echo "Error: Could not verify UDP server identity."
    else
        echo "Error: UDP server is absent, stale, or does not match the PID file."
    fi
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
