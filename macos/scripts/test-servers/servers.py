"""Local servers for ProxyAndServerNameTests: a TLS "cluster" and an HTTP CONNECT proxy.

    servers.py cluster LOG CERT.pem [CLIENT-CA.crt]     asks for a client certificate if a CA is given
    servers.py proxy   LOG [cert=PEM] [clientca=CRT] [user=NAME:PASSWORD] [answer=STATUS] [header=LINE]

Prints its port, then writes one JSON object per event to LOG. 127.0.0.1 only.
"""
import base64, json, socket, ssl, sys, threading, time

role, log = sys.argv[1], open(sys.argv[2], "a", buffering=1)
lock = threading.Lock()

def note(**event):
    with lock:
        log.write(json.dumps(event) + "\n")

def listen():
    s = socket.create_server(("127.0.0.1", 0))
    print(s.getsockname()[1], flush=True)
    return s

def tls(cert, client_ca=None):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert)
    if client_ca:
        ctx.load_verify_locations(client_ca)
        ctx.verify_mode = ssl.CERT_OPTIONAL
    ctx.sni_callback = lambda sock, name, c: note(who=role, sni=name)
    return ctx

def head(conn, seen=None):
    data = b""
    while b"\r\n\r\n" not in data:
        more = conn.recv(65536)
        if not more:
            return None, data
        data += more
    if seen is not None:
        seen += data
    top, rest = data.split(b"\r\n\r\n", 1)
    return top.decode("latin-1").split("\r\n"), rest

def field(lines, name):
    for line in lines[1:]:
        key, _, value = line.partition(":")
        if key.lower() == name:
            return value.strip()

def cluster_client(raw, ctx):
    try:
        conn = ctx.wrap_socket(raw, server_side=True)
    except Exception as e:
        return note(who=role, handshake=str(e))
    peer = conn.getpeercert() if ctx.verify_mode != ssl.CERT_NONE else None
    subject = dict(x[0] for x in peer["subject"]).get("commonName") if peer else None
    try:
        while True:
            lines, _ = head(conn)
            if lines is None:
                return
            method, path, _ = lines[0].split(" ")
            note(who=role, method=method, path=path, authorization=field(lines, "authorization"),
                 proxyauth=field(lines, "proxy-authorization"), host=field(lines, "host"), client=subject)
            if "watch=true" in path or "follow=true" in path:
                conn.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n")
                conn.sendall(b"line one\nline two\n")
                time.sleep(0.2)
                return
            meta = {"name": "default"}
            body = {"metadata": {"resourceVersion": "1"}, "items": [{"metadata": meta, "status": {"phase": "Active"}}],
                    "major": "1", "minor": "30"}
            if "/pods" in path:
                body["items"] = []
            out = json.dumps(body).encode()
            conn.sendall(b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % len(out) + out)
    except Exception as e:
        note(who=role, error=str(e))
    finally:
        conn.close()

def pump(a, b, seen=None):
    try:
        while True:
            data = a.recv(65536)
            if not data:
                break
            if seen is not None:
                seen += data
            b.sendall(data)
    except Exception:
        pass
    for s in (a, b):
        try:
            s.shutdown(socket.SHUT_RDWR)
        except Exception:
            pass

def proxy_client(raw, ctx, options):
    conn, seen = raw, bytearray()
    if ctx:
        try:
            conn = ctx.wrap_socket(raw, server_side=True)
        except Exception as e:
            return note(who=role, handshake=str(e))
        note(who=role, client=bool(conn.getpeercert()) if ctx.verify_mode != ssl.CERT_NONE else None)
    try:
        while True:
            lines, rest = head(conn, seen)
            if lines is None:
                return
            note(who=role, line=lines[0], proxyauth=field(lines, "proxy-authorization"),
                 authorization=field(lines, "authorization"))
            wanted = options.get("user")
            if wanted and field(lines, "proxy-authorization") != "Basic " + base64.b64encode(wanted.encode()).decode():
                conn.sendall(b"HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"lab\"\r\nContent-Length: 0\r\n\r\n")
                continue
            if "answer" in options:
                body = b"no"
                extra = options["header"].encode() + b"\r\n" if "header" in options else b""
                conn.sendall(b"HTTP/1.1 " + options["answer"].encode() + b"\r\n" + extra
                             + b"Content-Length: %d\r\n\r\n" % len(body) + body)
                continue
            if not lines[0].startswith("CONNECT "):
                conn.sendall(b"HTTP/1.1 400 Bad\r\nContent-Length: 0\r\n\r\n")
                continue
            host, _, port = lines[0].split(" ")[1].rpartition(":")
            # Every name is this Mac: the lab never talks to anything else.
            up = socket.create_connection(("127.0.0.1", int(port)))
            conn.sendall(b"HTTP/1.1 200 Connection established\r\n\r\n")
            threading.Thread(target=pump, args=(up, conn), daemon=True).start()
            if rest:
                up.sendall(rest)
            pump(conn, up, seen)
            return
    except Exception as e:
        note(who=role, error=str(e))
    finally:
        # Everything the proxy could read, whole.
        note(who=role, seen=base64.b64encode(bytes(seen)).decode())
        conn.close()

listener = listen()
if role == "cluster":
    ctx = tls(sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else None)
    serve = lambda c: cluster_client(c, ctx)
else:
    options = dict(a.split("=", 1) for a in sys.argv[3:])
    ctx = tls(options["cert"], options.get("clientca")) if "cert" in options else None
    serve = lambda c: proxy_client(c, ctx, options)
while True:
    c, _ = listener.accept()
    note(who=role, accepted=True)
    threading.Thread(target=serve, args=(c,), daemon=True).start()
