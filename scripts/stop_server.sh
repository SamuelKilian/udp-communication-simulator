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

PID_FILE="$PROJECT_DIR/logs/server.pid"
VENV_PYTHON="$PROJECT_DIR/.venv/bin/python"
SERVER_FILE="$PROJECT_DIR/server.py"

echo "================================"
echo " UDP Communication Simulator"
echo " Server Stop"
echo "================================"

# Check PID file
if [ ! -e "$PID_FILE" ] && [ ! -L "$PID_FILE" ]; then
    echo "No PID file found. Server may not be running."
    exit 1
fi

if process_utils_read_pid_file "$PID_FILE"; then
    :
else
    PID_FILE_STATUS=$?
    if [ "$PID_FILE_STATUS" -eq 2 ]; then
        echo "Error: Invalid PID file; refusing to signal any process."
    else
        echo "Error: PID file is unreadable; refusing to signal any process."
    fi
    exit 1
fi

# Check the PID, start time, executable, and exact command arguments.
SERVER_PID="$PROCESS_UTILS_PID"
SERVER_START_TIME="$PROCESS_UTILS_START_TIME"

remove_pid_file_if_current() {
    process_utils_read_pid_file "$PID_FILE" || return 1
    [ "$PROCESS_UTILS_PID" = "$SERVER_PID" ] || return 1
    [ "$PROCESS_UTILS_START_TIME" = "$SERVER_START_TIME" ] || return 1
    rm -f -- "$PID_FILE"
}

handle_unconfirmed_server() {
    local phase="$1"
    local zombie_status
    local presence_status

    if process_utils_is_recorded_zombie "$SERVER_PID" "$SERVER_START_TIME"; then
        if ! remove_pid_file_if_current; then
            echo "Error: Zombie server identity was confirmed, but the PID file changed; retaining it." >&2
            return 1
        fi
        if [ "$phase" = "after-sigterm" ]; then
            echo "Server process is a zombie; PID file removed and no additional signal sent."
        else
            echo "Server process is a zombie; PID file removed and no signal sent."
        fi
        return 0
    else
        zombie_status=$?
    fi

    if process_utils_pid_presence "$SERVER_PID"; then
        if [ "$zombie_status" -eq 2 ]; then
            echo "Error: Could not verify the process state; PID file retained and no signal sent." >&2
        else
            echo "Error: PID is live but does not match the server; PID file retained and no signal sent." >&2
        fi
        return 1
    else
        presence_status=$?
    fi

    case "$presence_status" in
        1)
            if ! remove_pid_file_if_current; then
                echo "Error: PID file changed before stale-file removal; retaining it." >&2
                return 1
            fi
            case "$phase" in
                after-sigterm) echo "Server stopped successfully." ;;
                before-sigterm) echo "Server process exited before SIGTERM; stale PID file removed." ;;
                after-sigterm-failed) echo "Server process exited before SIGTERM could be sent; stale PID file removed." ;;
                *) echo "Server process is absent; stale PID file removed; no signal sent." ;;
            esac
            return 0
            ;;
        *)
            echo "Error: Could not determine whether the PID exists; PID file retained and no signal sent." >&2
            return 1
            ;;
    esac
}

if process_utils_is_recorded_zombie "$SERVER_PID" "$SERVER_START_TIME"; then
    if ! remove_pid_file_if_current; then
        echo "Error: Zombie server identity was confirmed, but the PID file changed; retaining it." >&2
        exit 1
    fi
    echo "Server process is a zombie; PID file removed and no signal sent."
    exit 0
fi

if process_utils_is_server \
    "$SERVER_PID" \
    "$SERVER_START_TIME" \
    "$VENV_PYTHON" \
    "$SERVER_FILE"; then
    :
else
    SERVER_CHECK_STATUS=$?
    if [ "$SERVER_CHECK_STATUS" -eq 2 ]; then
        echo "Error: Could not verify server identity; PID file retained and no signal sent."
        exit 1
    fi

    if handle_unconfirmed_server initial; then
        exit 0
    fi
    exit 1
fi

if ! process_utils_read_pid_file "$PID_FILE" ||
   [ "$PROCESS_UTILS_PID" != "$SERVER_PID" ] ||
   [ "$PROCESS_UTILS_START_TIME" != "$SERVER_START_TIME" ]; then
    echo "Error: PID file changed before stop; refusing to signal."
    exit 1
fi

if process_utils_is_server \
    "$SERVER_PID" \
    "$SERVER_START_TIME" \
    "$VENV_PYTHON" \
    "$SERVER_FILE"; then
    :
else
    SERVER_CHECK_STATUS=$?
    if [ "$SERVER_CHECK_STATUS" -eq 2 ]; then
        echo "Error: Could not re-verify server identity; PID file retained and no signal sent."
        exit 1
    fi

    if handle_unconfirmed_server before-sigterm; then
        exit 0
    fi
    exit 1
fi

if ! kill -TERM "$SERVER_PID"; then
    if process_utils_is_server \
        "$SERVER_PID" \
        "$SERVER_START_TIME" \
        "$VENV_PYTHON" \
        "$SERVER_FILE"; then
        echo "Error: Could not send SIGTERM to the verified server process."
        exit 1
    else
        SERVER_CHECK_STATUS=$?
    fi

    if [ "$SERVER_CHECK_STATUS" -eq 2 ]; then
        echo "Error: Could not verify server after SIGTERM failed; PID file retained."
        exit 1
    fi

    if handle_unconfirmed_server after-sigterm-failed; then
        exit 0
    fi
    exit 1
fi

echo "Stopping UDP server (PID: $SERVER_PID)..."

# Wait for the same process instance to exit, not merely for the PID to vanish.
for ((i = 0; i < 5; i++)); do
    if process_utils_is_server \
        "$SERVER_PID" \
        "$SERVER_START_TIME" \
        "$VENV_PYTHON" \
        "$SERVER_FILE"; then
        sleep 1
    else
        SERVER_CHECK_STATUS=$?
        if [ "$SERVER_CHECK_STATUS" -eq 2 ]; then
            echo "Error: Could not verify server termination; PID file retained."
            exit 1
        fi

        if handle_unconfirmed_server after-sigterm; then
            exit 0
        fi
        exit 1
    fi
done

echo "Error: Server did not stop within 5 seconds."
exit 1
