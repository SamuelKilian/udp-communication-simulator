# UDP Communication Simulator

A Python project exploring UDP network communication using sockets.

## Current features

- UDP client-server communication over IPv4.
- Message transmission and reception using datagrams.
- Server acknowledgments (`ACK`).
- Client timeout handling when no response is received.

## Requirements

- Python 3
- No external dependencies.

## How to run

Open two terminals in the project directory.

**Terminal 1 — Start the server**

```bash
python server.py
```

**Terminal 2 — Start the client**

```bash
python client.py
```

## Concepts explored

- UDP sockets
- IP addresses and ports
- Datagram transmission
- Message encoding and decoding
- Timeouts and basic error handling

## Planned improvements

- Simulate packet loss, delay and duplication.
- Collect network communication statistics.
- Add automated tests with pytest.