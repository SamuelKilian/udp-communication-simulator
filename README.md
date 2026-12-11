# UDP Communication Simulator

A Python project exploring UDP network communication using sockets, with Bash scripts for environment setup, server management and automated communication testing.

## Features

- UDP client-server communication over IPv4.
- Message transmission and reception using datagrams.
- Server acknowledgments (`ACK`).
- Client timeout handling and error reporting.
- Bash automation for environment setup and server lifecycle management.
- Automated client-server communication tests.
- Process management using PID files and Linux signals.
- Server output logging.

## Requirements

- Python 3
- Bash
- Linux or WSL (Windows Subsystem for Linux)
- No external Python dependencies.

## Project Structure

```text
udp-communication-simulator/
├── client.py
├── server.py
├── scripts/
│   ├── setup.sh
│   ├── run_server.sh
│   ├── stop_server.sh
│   ├── run_client.sh
│   ├── run_tests.sh
│   └── cleanup.sh
├── logs/
│   └── .gitkeep
├── .gitignore
└── README.md
```

## Getting Started

### 1. Clone the repository

```bash
git clone https://github.com/SamuelKilian/udp-communication-simulator.git
cd udp-communication-simulator
```

### 2. Set up the environment

```bash
./scripts/setup.sh
```

This script creates a Python virtual environment and installs dependencies if a `requirements.txt` file is present.

### 3. Start the UDP server

```bash
./scripts/run_server.sh
```

The server runs in the background. Its process ID is stored in `logs/server.pid`, and its output is written to `logs/server.log`.

### 4. Run the UDP client

```bash
./scripts/run_client.sh
```

The client sends a `PING` message and waits for the server's acknowledgment.

Expected response:

```text
Message envoyé : PING
Réponse reçue de ('127.0.0.1', 5000) : ACK: PING
```

## Bash Automation

| Script | Description |
|---|---|
| `setup.sh` | Creates and validates the Python virtual environment. |
| `run_server.sh` | Starts the UDP server in the background. |
| `stop_server.sh` | Stops the server using its PID. |
| `run_client.sh` | Runs the UDP client after checking server availability. |
| `run_tests.sh` | Runs an automated client-server communication test. |
| `cleanup.sh` | Stops the server and optionally removes generated logs and the virtual environment. |

### Run automated tests

```bash
./scripts/run_tests.sh
```

The test runner starts the server if necessary, executes the client and cleans up the server if it started it.

### Stop the server manually

```bash
./scripts/stop_server.sh
```

### Clean up generated resources

```bash
./scripts/cleanup.sh
```

The cleanup script allows you to choose whether to delete logs and the Python virtual environment.

## Concepts Explored

### Networking
- UDP sockets
- IPv4 addresses and ports
- Datagram transmission
- Message encoding and decoding
- Client-server communication
- Timeouts and error handling

### Bash and Linux
- Shell scripting and automation
- Environment variables and command substitution
- Process management and PID files
- Linux signals (`SIGTERM`)
- Background processes and `nohup`
- Logging and exit codes
- Automated test execution

## Future Improvements

- Simulate packet loss, delay and duplication.
- Collect network communication statistics.
- Introduce more comprehensive automated tests.
- Integrate the project into a Jenkins CI/CD pipeline.
