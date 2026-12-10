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
SERVER_FILE="$PROJECT_DIR/server.py"

LOG_DIR="$PROJECT_DIR/logs"
LOG_FILE="$LOG_DIR/server.log"
PID_FILE="$LOG_DIR/server.pid"

stop_unrecorded_server() {
    local attempt
    local verification_status

    if process_utils_is_server \
        "$SERVER_PID" \
        "$SERVER_START_TIME" \
        "$VENV_PYTHON" \
        "$SERVER_FILE"; then
        :
    else
        verification_status=$?
        case "$verification_status" in
            1)
                if process_utils_is_recorded_zombie "$SERVER_PID" "$SERVER_START_TIME"; then
                    return 0
                fi
                if process_utils_pid_presence "$SERVER_PID"; then
                    echo "Could not confirm the unrecorded process; refusing to signal it." >&2
                    return 1
                else
                    verification_status=$?
                fi
                [ "$verification_status" -eq 1 ] && return 0
                echo "Could not confirm the unrecorded process; refusing to signal it." >&2
                return 1
                ;;
            2)
                echo "Could not verify the unrecorded process; refusing to signal it." >&2
                return 1
        esac
    fi

    if ! kill -TERM "$SERVER_PID"; then
        return 1
    fi

    for ((attempt = 0; attempt < 5; attempt++)); do
        if process_utils_is_server \
            "$SERVER_PID" \
            "$SERVER_START_TIME" \
            "$VENV_PYTHON" \
            "$SERVER_FILE"; then
            sleep 1
        else
            verification_status=$?
            case "$verification_status" in
                1)
                    if process_utils_is_recorded_zombie "$SERVER_PID" "$SERVER_START_TIME"; then
                        return 0
                    fi
                    if process_utils_pid_presence "$SERVER_PID"; then
                        echo "Unrecorded process identity changed; refusing further action." >&2
                        return 1
                    else
                        verification_status=$?
                    fi
                    [ "$verification_status" -eq 1 ] && return 0
                    echo "Unrecorded process identity changed; refusing further action." >&2
                    return 1
                    ;;
                2)
                    echo "Could not verify unrecorded process termination." >&2
                    return 1
                    ;;
            esac
        fi
    done

    return 1
}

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

# Check whether the PID file identifies a live server.
if [ -e "$PID_FILE" ] || [ -L "$PID_FILE" ]; then
    if process_utils_pid_file_is_stale "$PID_FILE" "$VENV_PYTHON" "$SERVER_FILE"; then
        echo "Stale or invalid PID file detected; it will be replaced after startup."
    else
        PID_FILE_STATUS=$?

        if [ "$PID_FILE_STATUS" -eq 1 ]; then
            OLD_PID="$PROCESS_UTILS_PID"
            OLD_START_TIME="$PROCESS_UTILS_START_TIME"
            echo "Server is already running."
            echo "PID: $OLD_PID"
            if [ "${RUN_TESTS_CAPTURE_STATUS:-false}" = true ]; then
                echo "SERVER_RESULT=already-running PID=$OLD_PID STARTTIME=$OLD_START_TIME"
            fi
            exit 0
        fi

        if [ "$PID_FILE_STATUS" -eq 3 ]; then
            echo "Error: PID file references a live process that is not this server; refusing to overwrite it."
            exit 1
        fi

        echo "Error: Could not verify the server PID file; refusing to start."
        exit 1
    fi
fi

# Start server in background
echo "Starting UDP server..."

nohup "$VENV_PYTHON" -u "$SERVER_FILE" \
    >> "$LOG_FILE" 2>&1 &

SERVER_PID=$!

if ! process_utils_get_start_time "$SERVER_PID"; then
    echo "Error: Could not inspect the new server process."
    tail -n 20 "$LOG_FILE"
    exit 1
fi

SERVER_START_TIME="$PROCESS_UTILS_START_TIME"

# Verify process startup
sleep 1

if process_utils_is_server \
    "$SERVER_PID" \
    "$SERVER_START_TIME" \
    "$VENV_PYTHON" \
    "$SERVER_FILE"; then
    :
else
    STARTUP_CHECK_STATUS=$?
    if [ "$STARTUP_CHECK_STATUS" -eq 2 ]; then
        echo "Error: Could not verify the started server process."
    else
        echo "Error: Server failed to start."
    fi
    tail -n 20 "$LOG_FILE"
    if ! stop_unrecorded_server; then
        echo "Warning: Could not safely stop the unrecorded server process."
    fi
    exit 1
fi

if ! PID_TMP_FILE="$(mktemp "$LOG_DIR/server.pid.XXXXXX")"; then
    echo "Error: Could not create a temporary PID file."
    if ! stop_unrecorded_server; then
        echo "Warning: Could not stop the unrecorded server process."
    fi
    exit 1
fi

if ! printf '%s %s\n' "$SERVER_PID" "$SERVER_START_TIME" > "$PID_TMP_FILE"; then
    rm -f -- "$PID_TMP_FILE"
    echo "Error: Could not write the server PID file."
    if ! stop_unrecorded_server; then
        echo "Warning: Could not stop the unrecorded server process."
    fi
    exit 1
fi

if process_utils_is_server \
    "$SERVER_PID" \
    "$SERVER_START_TIME" \
    "$VENV_PYTHON" \
    "$SERVER_FILE"; then
    :
else
    STARTUP_CHECK_STATUS=$?
    rm -f -- "$PID_TMP_FILE"
    if [ "$STARTUP_CHECK_STATUS" -eq 2 ]; then
        echo "Error: Could not verify server identity before installing its PID file."
    else
        echo "Error: Server exited or changed identity before its PID file could be installed."
    fi
    tail -n 20 "$LOG_FILE"
    if ! stop_unrecorded_server; then
        echo "Warning: Could not safely stop the unrecorded server process."
    fi
    exit 1
fi

if ! mv -f -- "$PID_TMP_FILE" "$PID_FILE"; then
    rm -f -- "$PID_TMP_FILE"
    echo "Error: Could not install the server PID file."
    if ! stop_unrecorded_server; then
        echo "Warning: Could not stop the unrecorded server process."
    fi
    exit 1
fi

echo "Server started successfully!"
echo "PID: $SERVER_PID"
echo "Log: $LOG_FILE"
if [ "${RUN_TESTS_CAPTURE_STATUS:-false}" = true ]; then
    echo "SERVER_RESULT=started PID=$SERVER_PID STARTTIME=$SERVER_START_TIME"
fi
