import socket

HOST = "127.0.0.1"
PORT = 5000

with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
    server.bind((HOST, PORT))

    print(f"Serveur UDP en écoute sur {HOST}:{PORT}")

    while True:
        data, address = server.recvfrom(1024)

        message = data.decode("utf-8")
        print(f"Message reçu de {address} : {message}")

        response = f"ACK: {message}"
        server.sendto(response.encode("utf-8"), address)

        print(f"Réponse envoyée à {address} : {response}")
