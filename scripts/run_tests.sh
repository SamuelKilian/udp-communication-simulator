#!/bin/bash

set -Eeuo pipefail

# Locate project directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

PROCESS_UTILS_FILE="$SCRIPT_DIR/process_utils.sh"

if [ ! -r "$PROCESS_UTILS_FILE" ]; then
    echo "Error: Process utilities not found or unreadable: $PROCESS_UTILS_FILE"
    exit 1
fi

source "$PROCESS_UTILS_FILE"

SERVER_FILE="$PROJECT_DIR/server.py"
PID_FILE="$PROJECT_DIR/logs/server.pid"
VENV_PYTHON="$PROJECT_DIR/.venv/bin/python"

RUN_SERVER="$SCRIPT_DIR/run_server.sh"
RUN_CLIENT="$SCRIPT_DIR/run_client.sh"
STOP_SERVER="$SCRIPT_DIR/stop_server.sh"
SETUP="$SCRIPT_DIR/setup.sh"

SERVER_STARTED_BY_TEST=false
TEST_SERVER_PID=""
TEST_SERVER_START_TIME=""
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

        if process_utils_read_pid_file "$PID_FILE" &&
           [ "$PROCESS_UTILS_PID" = "$TEST_SERVER_PID" ] &&
           [ "$PROCESS_UTILS_START_TIME" = "$TEST_SERVER_START_TIME" ]; then
            if process_utils_is_server \
                "$TEST_SERVER_PID" \
                "$TEST_SERVER_START_TIME" \
                "$VENV_PYTHON" \
                "$SERVER_FILE"; then
                if ! "$STOP_SERVER"; then
                    echo "Warning: Could not stop test server."
                    exit_code=1
                fi
            else
                SERVER_CHECK_STATUS=$?
                if [ "$SERVER_CHECK_STATUS" -eq 2 ]; then
                    echo "Could not verify test server identity; leaving it untouched."
                else
                    echo "Test server is absent or changed identity; not stopping another process."
                fi
                exit_code=1
            fi
        else
            echo "Test server PID file changed; refusing to stop another process."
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

# Check whether the PID file identifies a pre-existing server.
SERVER_RUNNING=false

if [ -e "$PID_FILE" ] || [ -L "$PID_FILE" ]; then
    if process_utils_read_pid_file "$PID_FILE"; then
        SERVER_PID="$PROCESS_UTILS_PID"
        SERVER_START_TIME="$PROCESS_UTILS_START_TIME"

        if process_utils_is_server \
            "$SERVER_PID" \
            "$SERVER_START_TIME" \
            "$VENV_PYTHON" \
            "$SERVER_FILE"; then
            SERVER_RUNNING=true
        else
            SERVER_CHECK_STATUS=$?
            if [ "$SERVER_CHECK_STATUS" -eq 2 ]; then
                echo "Error: Could not verify server identity; refusing to run tests."
                exit 1
            fi

            if process_utils_is_recorded_zombie "$SERVER_PID" "$SERVER_START_TIME"; then
                echo "Stale server PID file refers to a confirmed zombie process."
            else
                if process_utils_pid_presence "$SERVER_PID"; then
                    echo "Error: PID file refers to a live process that is not this server; refusing to run tests."
                    exit 1
                else
                    PID_PRESENCE_STATUS=$?
                fi

                if [ "$PID_PRESENCE_STATUS" -eq 1 ]; then
                    echo "Stale or unrelated server PID file detected."
                else
                    echo "Error: Could not verify the PID file process state; refusing to run tests."
                    exit 1
                fi
            fi
        fi
    else
        PID_FILE_STATUS=$?
        if [ "$PID_FILE_STATUS" -eq 2 ]; then
            echo "Invalid server PID file detected; the launcher will replace it."
        else
            echo "Error: Server PID file is unreadable."
            exit 1
        fi
    fi
fi

# Start server if necessary
if [ "$SERVER_RUNNING" = false ]; then
    echo ""
    echo "Starting test server..."

    if SERVER_OUTPUT="$(RUN_TESTS_CAPTURE_STATUS=true "$RUN_SERVER")"; then
        printf '%s\n' "$SERVER_OUTPUT"
    else
        RUN_SERVER_STATUS=$?
        printf '%s\n' "$SERVER_OUTPUT"
        exit "$RUN_SERVER_STATUS"
    fi

    SERVER_RESULT_LINE="${SERVER_OUTPUT##*$'\n'}"
    if [[ "$SERVER_RESULT_LINE" =~ ^SERVER_RESULT=started[[:space:]]PID=([1-9][0-9]*)[[:space:]]STARTTIME=([0-9]+)$ ]]; then
        TEST_SERVER_PID="${BASH_REMATCH[1]}"
        TEST_SERVER_START_TIME="${BASH_REMATCH[2]}"
        SERVER_STARTED_BY_TEST=true
    elif [[ "$SERVER_RESULT_LINE" =~ ^SERVER_RESULT=already-running[[:space:]]PID=([1-9][0-9]*)[[:space:]]STARTTIME=([0-9]+)$ ]]; then
        echo "A server was started by another invocation; leaving it running."
    else
        echo "Error: Server launcher returned no recognizable start status."
        exit 1
    fi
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
