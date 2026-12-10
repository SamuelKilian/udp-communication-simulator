#!/bin/bash

set -euo pipefail

# Locate the project directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

echo "================================"
echo " UDP Communication Simulator"
echo " Environment Setup"
echo "================================"

# Check Python 3
if ! command -v python3 >/dev/null 2>&1; then
    echo "Error: Python 3 is not installed."
    exit 1
fi

echo "Python 3 detected: $(python3 --version)"

# Create virtual environment

# Check virtual environment
VENV_DIR="$PROJECT_DIR/.venv"

if [ -x "$VENV_DIR/bin/python" ] && \
   "$VENV_DIR/bin/python" --version >/dev/null 2>&1 && \
   "$VENV_DIR/bin/python" -m pip --version >/dev/null 2>&1; then

    echo "Virtual environment is valid."

else
    echo "Virtual environment is missing or invalid."

    if [ -e "$VENV_DIR" ]; then
        echo "Removing incomplete environment..."
        rm -rf "$VENV_DIR"
    fi

    echo "Creating virtual environment..."
    python3 -m venv "$VENV_DIR"

    if ! "$VENV_DIR/bin/python" -m pip --version >/dev/null 2>&1; then
        echo "Error: Virtual environment validation failed."
        exit 1
    fi

    echo "Virtual environment created successfully."
fi


# Install dependencies if requirements.txt exists
if [ -f "$PROJECT_DIR/requirements.txt" ]; then
    echo "Installing dependencies..."
    "$PROJECT_DIR/.venv/bin/python" -m pip install -r "$PROJECT_DIR/requirements.txt"
else
    echo "No requirements.txt found."
    echo "No external dependencies to install."
fi

echo "================================"
echo "Setup completed successfully!"
echo "================================"
