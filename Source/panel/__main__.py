import os
import socket

import uvicorn

from .app import app
from .control import HOST, PORT

address = str(HOST), PORT
if os.getenv("LISTEN_PID") == str(os.getpid()) and os.getenv("LISTEN_FDS") == "1":
    listener = socket.socket(fileno=3)
    if listener.family != socket.AF_INET or listener.getsockname() != address:
        raise SystemExit("Unerwarteter Verwaltungssocket.")
elif HOST.is_loopback and "LISTEN_PID" not in os.environ:
    listener = socket.create_server(address)
else:
    raise SystemExit("Privaten Socket mit systemd aktivieren.")

with listener:
    config = uvicorn.Config(app, proxy_headers=False, access_log=False, server_header=False,
                            limit_concurrency=40, timeout_keep_alive=5, ws="none")
    uvicorn.Server(config).run(sockets=[listener])
