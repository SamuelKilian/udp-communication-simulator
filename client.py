import socket
import sys #Jenkins pourrait croire que le test a réussi alors que le serveur n'a jamais répondu.

HOST = "127.0.0.1"
PORT = 5000
TIMEOUT = 2

message = "PING"

with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as client:
    client.settimeout(TIMEOUT)

    client.sendto(message.encode("utf-8"), (HOST, PORT))
    print(f"Message envoyé : {message}")

    try:
        data, address = client.recvfrom(1024)
        response = data.decode("utf-8")

        print(f"Réponse reçue de {address} : {response}")

    except socket.timeout:
        print("Aucune réponse reçue : délai dépassé.")
        sys.exit(1)
