"""The only connection to the server is the management Unix socket."""
import ipaddress
import os

import httpx

HOST = ipaddress.IPv4Address(os.getenv("ADMIN_HOST", "127.0.0.1"))
PORT = 4070 if not HOST.is_loopback else int(os.getenv("HUMANOIDS_PANEL_TEST_PORT", "4070"))
NETWORKS = [ipaddress.IPv4Network(cidr.strip(), strict=False)
            for cidr in os.getenv("ADMIN_PEERS", "127.0.0.1/32").split(",")]
PRIVATE = [ipaddress.IPv4Network(net) for net in
           ("10.0.0.0/8", "192.168.0.0/16", "172.16.0.0/12", "127.0.0.1/32")]
if not any(HOST in net for net in PRIVATE) or any(not net.prefixlen for net in NETWORKS):
    raise ValueError("Private Bindung und erlaubte Quellnetze angeben.")
ADDRESS = f"{HOST}:{PORT}"
ORIGIN = "http://" + ADDRESS


def permitted(request):
    if request.scope.get("server") != (str(HOST), PORT) or not request.client:
        return False
    if request.headers.getlist("host") != [ADDRESS]:
        return False
    origins = request.headers.getlist("origin")
    if (origins or request.method != "GET") and origins != [ORIGIN]:
        return False
    return any(ipaddress.ip_address(request.client.host) in network for network in NETWORKS)


class Unavailable(Exception):
    pass


def client():
    path = os.getenv("HUMANOIDS_PANEL_SOCKET", "/run/humanoids-control.sock")
    return httpx.AsyncClient(base_url="http://localhost/v1/", timeout=10,
                             transport=httpx.AsyncHTTPTransport(uds=path, trust_env=False),
                             trust_env=False)


async def call(request, route, data=None):
    try:
        connection = request.app.state.control
        result = await (connection.get(route) if data is None else connection.post(route, json=data))
        if result.is_success:
            return result.json()
        if result.headers.get("content-type", "").startswith("application/json"):
            raise Unavailable(result.json().get("error") or "Auftrag abgelehnt.")
        raise Unavailable(f"Die Steuerung hat den Aufruf abgelehnt (HTTP {result.status_code}).")
    except (httpx.HTTPError, ValueError) as error:
        raise Unavailable("Keine Antwort vom Verwaltungsdienst.") from error
