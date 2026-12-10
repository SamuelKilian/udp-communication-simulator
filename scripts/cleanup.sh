#!/bin/bash
set -euo pipefail

# Locate project directories
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

PID_FILE="$PROJECT_DIR/logs/server.pid"
LOG_FILE="$PROJECT_DIR/logs/server.log"
VENV_DIR="$PROJECT_DIR/.venv"

STOP_SERVER="$SCRIPT_DIR/stop_server.sh"

echo "================================"
echo " UDP Communication Simulator"
echo " Project Cleanup"
echo "================================"

# Stop the server if a PID file exists
if [ -f "$PID_FILE" ]; then
    echo "Server PID file detected."

    if "$STOP_SERVER"; then
        echo "Server cleanup completed."
    else
        echo "Warning: Could not stop the server."
        echo "Please investigate before continuing."
        exit 1
    fi
else
    echo "No server PID file found."
fi

# Remove generated logs
if [ -f "$LOG_FILE" ]; then
    read -r -p "Delete server logs? (y/N): " answer

    if [[ "$answer" =~ ^[Yy]$ ]]; then
        rm -f "$LOG_FILE"
        echo "Server logs deleted."
    else
        echo "Server logs preserved."
    fi
fi

# Remove virtual environment
if [ -d "$VENV_DIR" ]; then
    read -r -p "Delete Python virtual environment? (y/N): " answer

    if [[ "$answer" =~ ^[Yy]$ ]]; then
        rm -rf "$VENV_DIR"
        echo "Virtual environment deleted."
    else
        echo "Virtual environment preserved."
    fi
fi

echo "================================"
echo "Cleanup completed!"
echo "================================"
