#!/bin/bash

set -Eeuo pipefail

# Locate project directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

SERVER_FILE="$PROJECT_DIR/server.py"
PID_FILE="$PROJECT_DIR/logs/server.pid"

RUN_SERVER="$SCRIPT_DIR/run_server.sh"
RUN_CLIENT="$SCRIPT_DIR/run_client.sh"
STOP_SERVER="$SCRIPT_DIR/stop_server.sh"
SETUP="$SCRIPT_DIR/setup.sh"

SERVER_STARTED_BY_TEST=false
TEST_STATUS=0

echo "================================"
echo " UDP Communication Simulator"
echo " Automated Test Runner"
echo "================================"

# Cleanup function
cleanup() {
    local exit_code=$?

    trap - EXIT

    if [ "$SERVER_STARTED_BY_TEST" = true ]; then
        echo ""
        echo "Cleaning up test server..."

        if ! "$STOP_SERVER"; then
            echo "Warning: Could not stop test server."
            exit_code=1
        fi
    else
        echo ""
        echo "Existing server left running."
    fi

    if [ "$exit_code" -eq 0 ]; then
        echo "All tests passed!"
    else
        echo "Tests failed (exit code: $exit_code)."
    fi

    exit "$exit_code"
}

trap cleanup EXIT

# Check required scripts
for script in "$SETUP" "$RUN_SERVER" "$RUN_CLIENT" "$STOP_SERVER"; do
    if [ ! -x "$script" ]; then
        echo "Error: Required script missing or not executable:"
        echo "$script"
        exit 1
    fi
done

# Prepare Python environment
"$SETUP"

# Check server file
if [ ! -f "$SERVER_FILE" ]; then
    echo "Error: server.py not found."
    exit 1
fi

# Check whether the server is already running
SERVER_RUNNING=false

if [ -f "$PID_FILE" ]; then
    SERVER_PID="$(cat "$PID_FILE")"

    if [[ "$SERVER_PID" =~ ^[0-9]+$ ]] && \
       kill -0 "$SERVER_PID" 2>/dev/null; then

        PROCESS_CMD="$(tr '\0' ' ' < "/proc/$SERVER_PID/cmdline")"

        if [[ "$PROCESS_CMD" == *"$SERVER_FILE"* ]]; then
            SERVER_RUNNING=true
        else
            echo "Removing unrelated or stale PID file..."
            rm -f "$PID_FILE"
        fi
    else
        echo "Removing stale PID file..."
        rm -f "$PID_FILE"
    fi
fi

# Start server if necessary
if [ "$SERVER_RUNNING" = false ]; then
    echo ""
    echo "Starting test server..."

    "$RUN_SERVER"
    SERVER_STARTED_BY_TEST=true
else
    echo "Using existing UDP server."
fi

# Run client test
echo ""
echo "Running UDP communication test..."

if "$RUN_CLIENT"; then
    TEST_STATUS=0
else
    TEST_STATUS=$?
    echo "UDP communication test failed."
    exit "$TEST_STATUS"
fi
