#!/usr/bin/env python3
"""LocalSend sender for the shell's drop shelf (LocalSend.qml / LocalSendDrop.qml).

Speaks LocalSend protocol v2 (github.com/localsend/protocol) directly, stdlib
only, so sending needs neither the LocalSend app running nor its window.
Receiving stays the app's job: this never binds TCP 53317 (the app's server),
only the multicast UDP port, shared with SO_REUSEADDR/REUSEPORT.

  localsend.py discover [seconds]     one JSON line per device found, then {"done": true}
  localsend.py send <ip> <port> <http|https> <file>...
                                      JSON progress lines: waiting / sending
                                      (bytes) / done / error; SIGTERM cancels
                                      (tells the receiver, too)
  localsend.py serve <folder>         receive: LocalSend server on 53317 (see serve())

Discovery does both of the protocol's ways at once:
- multicast: announce on 224.0.0.167:53317. Peers answer by POSTing /register
  to *our* port -- which we don't serve (that's the app's) -- and fall back to a
  UDP multicast reply ("announce": false) when that fails, so the replies we
  can hear arrive as UDP. Peers also announce themselves on start-up.
- HTTP scan: POST /api/localsend/v2/register to every address of the local
  /24s (the protocol's "legacy" fallback). This also catches peers whose
  register-to-us went to a running LocalSend app instead of falling back to
  UDP, and networks that drop multicast (common on Wi-Fi).
"""
import concurrent.futures
import hashlib
import http.client
import ipaddress
import json
import mimetypes
import os
import signal
import socket
import ssl
import struct
import sys
import threading
import time
import uuid

GROUP = "224.0.0.167"
PORT = 53317
API = "/api/localsend/v2"
STATE = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "sichos")

CERT = os.path.join(STATE, "localsend-cert.pem")
KEY = os.path.join(STATE, "localsend-key.pem")


def ensure_cert():
    """Our own self-signed client certificate (made once with openssl).

    LocalSend 1.17+ (protocol 2.2) asks the connecting side for a TLS client
    certificate and drops the handshake without one ("tlsv13 alert certificate
    required" -- seen against the Android app): no certificate, no /register
    answer and no upload. Its SHA-256 is our fingerprint, as the protocol says.
    """
    if not (os.path.exists(CERT) and os.path.exists(KEY)):
        import subprocess
        os.makedirs(STATE, exist_ok=True)
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "3650",
                        "-subj", "/CN=LocalSend User", "-keyout", KEY, "-out", CERT],
                       check=True, capture_output=True)
        os.chmod(KEY, 0o600)
    with open(CERT) as f:
        der = ssl.PEM_cert_to_DER_cert(f.read())
    return hashlib.sha256(der).hexdigest().upper()


FINGERPRINT = ensure_cert()
# Peers' certificates are self-signed too; the fingerprint is what identifies
# a peer, and we only send, so there's nothing to verify against.
CTX = ssl.create_default_context()
CTX.check_hostname = False
CTX.verify_mode = ssl.CERT_NONE
CTX.load_cert_chain(CERT, KEY)


def out(obj):
    print(json.dumps(obj), flush=True)


def info():
    return {
        "alias": socket.gethostname().split(".")[0],
        "version": "2.1",
        "deviceModel": "SichOS",
        "deviceType": "desktop",
        "fingerprint": FINGERPRINT,
        "port": PORT,
        "protocol": "https",
        "download": False,
    }


def local_nets():
    """(own addresses, /24 networks) of every IPv4 interface that's up, bar loopback/VPN."""
    import subprocess
    own, nets = set(), set()
    try:
        data = json.loads(subprocess.run(["ip", "-j", "-4", "addr"], capture_output=True, text=True).stdout)
    except Exception:
        return own, nets
    for iface in data:
        name = iface.get("ifname", "")
        if name == "lo" or name.startswith(("proton", "wg", "tun", "docker", "virbr", "veth")):
            continue
        for a in iface.get("addr_info", []):
            ip = a.get("local")
            if not ip:
                continue
            own.add(ip)
            net = ipaddress.ip_network(f"{ip}/{max(a.get('prefixlen', 24), 24)}", strict=False)
            nets.add(net)
    return own, nets


def conn(ip, port, proto, timeout):
    if proto == "https":
        return http.client.HTTPSConnection(ip, port, timeout=timeout, context=CTX)
    return http.client.HTTPConnection(ip, port, timeout=timeout)


def discover(seconds):
    me = info()
    own, nets = local_nets()
    seen = {}
    lock = threading.Lock()

    def found(ip, d, port=None, proto=None):
        if not isinstance(d, dict) or d.get("fingerprint") == me["fingerprint"]:
            return
        # The LocalSend app on this same PC answers too; you don't send to yourself.
        if ip in own:
            return
        key = d.get("fingerprint") or ip
        dev = {
            "id": key,
            "ip": ip,
            "port": int(d.get("port") or port or PORT),
            "protocol": d.get("protocol") or proto or "https",
            "alias": d.get("alias") or ip,
            "model": d.get("deviceModel") or "",
            "type": d.get("deviceType") or "desktop",
        }
        with lock:
            if key in seen:
                return
            seen[key] = dev
        out(dev)

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
    sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
    except OSError:
        pass
    listening = True
    try:
        sock.bind(("", PORT))
        for ip in own or {"0.0.0.0"}:
            try:
                sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP,
                                socket.inet_aton(GROUP) + socket.inet_aton(ip))
            except OSError:
                pass
    except OSError:
        listening = False
    sock.settimeout(0.3)

    def announce():
        msg = json.dumps(dict(me, announce=True)).encode()
        for ip in own:
            try:
                s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
                s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)
                s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(ip))
                s.sendto(msg, (GROUP, PORT))
                s.close()
            except OSError:
                pass

    def probe(ip):
        # A bare TCP connect first, with a short timeout (a phone on Wi-Fi
        # power saving answered in ~300 ms, so not too short): most of the /24 is
        # empty, and waiting out an HTTP timeout per address (both schemes)
        # made a 4 s search reach only a fraction of the network.
        try:
            socket.create_connection((ip, PORT), timeout=1.5).close()
        except OSError:
            return
        body = json.dumps(me)
        for proto in ("https", "http"):
            try:
                c = conn(ip, PORT, proto, 2)
                c.request("POST", API + "/register", body, {"Content-Type": "application/json"})
                r = c.getresponse()
                if r.status == 200:
                    found(ip, json.loads(r.read() or b"{}"), PORT, proto)
                    return
            except (OSError, ValueError, http.client.HTTPException):
                pass  # TLS refused: maybe an http-mode peer, try that

    hosts = [str(h) for n in nets for h in n.hosts() if str(h) not in own]
    pool = concurrent.futures.ThreadPoolExecutor(max_workers=256)
    for h in hosts:
        pool.submit(probe, h)

    end = time.time() + seconds
    next_announce = 0
    while time.time() < end:
        if time.time() >= next_announce:
            announce()
            next_announce = time.time() + 1.0
        if not listening:
            time.sleep(0.3)
            continue
        try:
            data, (ip, _) = sock.recvfrom(65535)
        except socket.timeout:
            continue
        except OSError:
            break
        try:
            d = json.loads(data)
        except ValueError:
            continue
        found(ip, d)
    pool.shutdown(wait=False, cancel_futures=True)
    out({"done": True})
    os._exit(0)  # don't wait for straggling probes


def send(ip, port, proto, paths):
    files, meta = {}, {}
    for p in paths:
        try:
            st = os.stat(p)
        except OSError as e:
            out({"error": f"{os.path.basename(p)}: {e.strerror}"})
            return 1
        if not os.path.isfile(p):
            out({"error": f"{os.path.basename(p)} is a folder"})
            return 1
        fid = uuid.uuid4().hex
        files[fid] = p
        meta[fid] = {
            "id": fid,
            "fileName": os.path.basename(p),
            "size": st.st_size,
            "fileType": mimetypes.guess_type(p)[0] or "application/octet-stream",
            "sha256": None,
            "preview": None,
            "metadata": {"modified": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(st.st_mtime))},
        }
    total = sum(m["size"] for m in meta.values())
    session = {"id": None}

    def cancel(*_):
        if session["id"]:
            try:
                c = conn(ip, port, proto, 2)
                c.request("POST", f"{API}/cancel?sessionId={session['id']}")
                c.getresponse()
            except Exception:
                pass
        out({"error": "cancelled"})
        os._exit(1)

    signal.signal(signal.SIGTERM, cancel)
    signal.signal(signal.SIGINT, cancel)

    out({"status": "waiting", "total": total})
    try:
        # Blocks until the person on the other end accepts (no timeout: they
        # may take a while; the shelf's Cancel is the way out).
        c = conn(ip, port, proto, None)
        c.request("POST", API + "/prepare-upload", json.dumps({"info": info(), "files": meta}),
                  {"Content-Type": "application/json"})
        r = c.getresponse()
        body = r.read()
    except (OSError, http.client.HTTPException) as e:
        out({"error": f"couldn't reach the device ({e})"})
        return 1
    if r.status == 204:
        out({"status": "done"})
        return 0
    if r.status != 200:
        out({"error": {401: "the device asks for a PIN", 403: "declined",
                       409: "the device is busy with another transfer",
                       429: "too many requests, try again shortly"}.get(r.status, f"error {r.status}")})
        return 1
    resp = json.loads(body)
    session["id"] = resp.get("sessionId")
    tokens = resp.get("files") or {}
    sent = 0
    out({"status": "sending", "sent": 0, "total": total})
    last = 0.0
    for fid, path in files.items():
        tok = tokens.get(fid)
        if not tok:  # receiver skipped this one
            sent += meta[fid]["size"]
            continue
        try:
            c = conn(ip, port, proto, 60)
            c.putrequest("POST", f"{API}/upload?sessionId={session['id']}&fileId={fid}&token={tok}")
            c.putheader("Content-Length", str(meta[fid]["size"]))
            c.putheader("Content-Type", "application/octet-stream")
            c.endheaders()
            with open(path, "rb") as f:
                while True:
                    chunk = f.read(256 * 1024)
                    if not chunk:
                        break
                    c.send(chunk)
                    sent += len(chunk)
                    now = time.time()
                    if now - last > 0.15:
                        out({"status": "sending", "sent": sent, "total": total})
                        last = now
            r = c.getresponse()
            r.read()
        except (OSError, http.client.HTTPException) as e:
            out({"error": f"transfer failed ({e})"})
            return 1
        if r.status != 200:
            out({"error": "cancelled by the device" if r.status in (403, 409) else f"upload error {r.status}"})
            return 1
    out({"status": "done"})
    return 0



# --- receiving -------------------------------------------------------------

PART = ".localsend-part"


def unique_path(folder, rel):
    """Where to save `rel` (a peer's fileName, may carry a folder path) under
    `folder`: never outside it, never over an existing file ("a (1).jpg")."""
    parts = [p for p in rel.replace("\\", "/").split("/") if p not in ("", ".", "..")]
    if not parts:
        parts = ["file"]
    path = os.path.join(folder, *parts)
    base, ext = os.path.splitext(path)
    n = 1
    while os.path.exists(path):
        path = f"{base} ({n}){ext}"
        n += 1
    return path


CONFIG = os.path.expanduser("~/.config/quickshell/localsend.json")


def trusted_ids():
    """Fingerprints LocalSend.qml marked trusted (read per request, so a
    change applies at once)."""
    try:
        with open(CONFIG) as f:
            return {t.get("id") for t in json.load(f).get("trusted", []) if isinstance(t, dict)}
    except (OSError, ValueError):
        return set()


def server_tls():
    """Returns wrap(raw_socket) -> TLS connection object for the HTTP handler,
    with `.fingerprint` = the SHA-256 (uppercase hex, like LocalSend's) of
    the certificate the sender presented, or None.

    The stdlib ssl module can only take a client certificate it can verify
    against a CA, and LocalSend's are self-signed, so with it the server
    can't ask for one at all. pyOpenSSL can ask, accept any, and hand it over
    -- that's what makes "trusted device" mean the device's own key rather
    than a fingerprint anyone on the network has heard announced. Without
    pyOpenSSL, receiving still works, just with no fingerprint (no trust)."""
    try:
        from OpenSSL import SSL
    except ImportError:
        sctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        sctx.load_cert_chain(CERT, KEY)

        def wrap_std(sock):
            return sctx.wrap_socket(sock, server_side=True)
        return wrap_std

    import io
    ctx = SSL.Context(SSL.TLS_SERVER_METHOD)
    ctx.use_certificate_file(CERT)
    ctx.use_privatekey_file(KEY)
    # VERIFY_PEER without FAIL_IF_NO_PEER_CERT: ask for a certificate, take
    # whatever comes (or nothing); identity is the fingerprint, not a CA.
    ctx.set_verify(SSL.VERIFY_PEER, lambda conn, cert, errno, depth, ok: True)

    class Raw(io.RawIOBase):
        def __init__(self, conn):
            self.conn = conn

        def readable(self):
            return True

        def readinto(self, b):
            try:
                return self.conn.recv_into(b)
            except (SSL.ZeroReturnError, SSL.SysCallError):
                return 0

    class Conn:
        """Just enough of a socket for socketserver/http.server."""
        def __init__(self, conn, sock, fingerprint):
            self.conn, self.sock, self.fingerprint = conn, sock, fingerprint

        def makefile(self, mode="rb", buffering=-1):
            return io.BufferedReader(Raw(self.conn), 64 * 1024)

        def sendall(self, data):
            self.conn.sendall(bytes(data))

        def shutdown(self, how):
            try:
                self.conn.shutdown()
            except SSL.Error:
                pass

        def close(self):
            self.sock.close()

    def wrap(sock):
        # A handshake that stalls gives up after 30 s. Not sock.settimeout():
        # that makes the socket non-blocking underneath, and pyOpenSSL then
        # raises WantReadError mid-handshake; a kernel receive timeout keeps
        # it blocking (a stall surfaces as WantReadError -> dropped).
        tv = struct.pack("ll", 30, 0)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVTIMEO, tv)
        conn = SSL.Connection(ctx, sock)
        conn.set_accept_state()
        conn.do_handshake()
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVTIMEO, struct.pack("ll", 0, 0))
        cert = conn.get_peer_certificate()
        fp = None
        if cert is not None:
            from cryptography.hazmat.primitives.serialization import Encoding
            fp = hashlib.sha256(cert.to_cryptography().public_bytes(Encoding.DER)).hexdigest().upper()
        return Conn(conn, sock, fp)
    return wrap



def serve(folder):
    """LocalSend receiver, run by LocalSend.qml while "Receive files" is on.

    HTTPS on TCP 53317 with our certificate (fails with {"event":"error",
    "error":"port"} if the LocalSend app already holds it), answering
    /register, /prepare-upload, /upload and /cancel, plus the multicast side:
    announce once at start and answer other devices' announcements.

    stdout events (JSON lines): peer (a device seen: announced itself or
    registered with us), request (wants to send: id, alias, deviceType,
    files [{name, size}], total), text (a text message: alias, text),
    progress (id, received, total), done (id, paths), cancelled / expired
    (id), error. stdin: "accept <id>" / "decline <id>" answer a request (it
    expires after 60 s, sender told 403), "cancel <id>" ends a transfer.
    """
    import http.server
    import socketserver

    os.makedirs(folder, exist_ok=True)
    # A transfer cut off by the server stopping (every quickshell reload
    # restarts it) leaves a partial file behind.
    for root_, _, names in os.walk(folder):
        for n in names:
            if n.endswith(PART):
                try:
                    os.unlink(os.path.join(root_, n))
                except OSError:
                    pass
        break  # top level only
    me = info()
    own, _ = local_nets()
    lock = threading.Lock()
    pending = {}   # request id -> {"event": Event, "answer": None|bool}
    sessions = {}  # sessionId -> {...}

    def emit(obj):
        with lock:
            out(obj)

    def peer(ip, d, port=None, proto=None):
        if not isinstance(d, dict) or d.get("fingerprint") == FINGERPRINT or ip in own:
            return
        emit({"event": "peer", "id": d.get("fingerprint") or ip, "ip": ip,
              "port": int(d.get("port") or port or PORT), "protocol": d.get("protocol") or proto or "https",
              "alias": d.get("alias") or ip, "model": d.get("deviceModel") or "",
              "type": d.get("deviceType") or "desktop"})

    def stdin_loop():
        for line in sys.stdin:
            cmd, _, rid = line.strip().partition(" ")
            if cmd in ("accept", "decline") and rid in pending:
                pending[rid]["answer"] = cmd == "accept"
                pending[rid]["event"].set()
            elif cmd == "cancel":
                for sid, ses in list(sessions.items()):
                    if ses["rid"] == rid:
                        ses["cancelled"] = True
        os._exit(0)  # the shell went away

    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *a):
            pass

        def reply(self, code, obj=None):
            body = json.dumps(obj).encode() if obj is not None else b""
            self.send_response(code)
            if obj is not None:
                self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def body_json(self):
            n = int(self.headers.get("Content-Length") or 0)
            return json.loads(self.rfile.read(n) or b"{}") if n else {}

        def query(self):
            from urllib.parse import urlparse, parse_qs
            u = urlparse(self.path)
            return u.path, {k: v[0] for k, v in parse_qs(u.query).items()}

        def do_GET(self):
            path, _ = self.query()
            if path == API + "/info":
                return self.reply(200, me)
            self.reply(404)

        def do_POST(self):
            path, q = self.query()
            ip = self.client_address[0]
            try:
                if path == API + "/register":
                    d = self.body_json()
                    peer(ip, d)
                    return self.reply(200, me)
                if path == API + "/prepare-upload":
                    return self.prepare(ip, self.body_json())
                if path == API + "/upload":
                    return self.upload(ip, q)
                if path == API + "/cancel":
                    ses = sessions.pop(q.get("sessionId"), None)
                    if ses:
                        ses["cancelled"] = True
                        emit({"event": "cancelled", "id": ses["rid"]})
                    return self.reply(200)
            except (ValueError, KeyError):
                return self.reply(400, {"message": "Invalid body"})
            self.reply(404)

        def prepare(self, ip, d):
            sender = d.get("info") or {}
            files = d.get("files") or {}
            if not files:
                return self.reply(400, {"message": "No files"})
            # One transfer at a time -- but a session the sender abandoned
            # after Accept (app backgrounded, Wi-Fi gone) mustn't block every
            # later one: idle for 2 minutes, it's forgotten.
            now = time.time()
            for sid in [k for k, v in sessions.items() if v["cancelled"] or v["finished"] or now - v["t"] > 120]:
                sessions.pop(sid, None)
            if sessions:
                return self.reply(409, {"message": "Blocked by another session"})
            peer(ip, sender)
            alias = sender.get("alias") or ip
            # A text message: one text file whose content is its preview.
            only = list(files.values())
            if len(only) == 1 and (only[0].get("fileType") or "").startswith("text/") and only[0].get("preview"):
                emit({"event": "text", "alias": alias, "type": sender.get("deviceType") or "desktop",
                      "text": only[0]["preview"]})
                return self.reply(204)
            rid = uuid.uuid4().hex[:12]
            total = sum(int(f.get("size") or 0) for f in files.values())
            ev = threading.Event()
            # Who's asking, by the certificate it connected with (None: it
            # sent none, or pyOpenSSL is missing) -- never the body's
            # fingerprint, which every device broadcasts in its announcements.
            fp = getattr(self.connection, "fingerprint", None)
            trusted = bool(fp) and fp in trusted_ids()
            pending[rid] = {"event": ev, "answer": True if trusted else None}
            emit({"event": "request", "id": rid, "alias": alias, "type": sender.get("deviceType") or "desktop",
                  "files": [{"name": f.get("fileName") or "file", "size": int(f.get("size") or 0)} for f in files.values()],
                  "total": total, "fp": fp, "trusted": trusted})
            if not trusted:
                ev.wait(60)
            answer = pending.pop(rid)["answer"]
            if answer is None:
                emit({"event": "expired", "id": rid})
            if not answer:
                return self.reply(403, {"message": "Rejected"})
            sid = uuid.uuid4().hex
            tokens = {fid: uuid.uuid4().hex for fid in files}
            sessions[sid] = {"rid": rid, "ip": ip, "files": files, "tokens": tokens, "done": set(),
                             "paths": [], "received": 0, "total": total, "cancelled": False, "finished": False,
                             "t": time.time()}
            self.reply(200, {"sessionId": sid, "files": tokens})

        def upload(self, ip, q):
            ses = sessions.get(q.get("sessionId"))
            fid = q.get("fileId")
            if not ses or ses["ip"] != ip or ses["tokens"].get(fid) != q.get("token") or fid in ses["done"]:
                return self.reply(403, {"message": "Invalid token or IP address"})
            n = int(self.headers.get("Content-Length") or 0)
            dest = unique_path(folder, ses["files"][fid].get("fileName") or "file")
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            # Own suffix, not ".part": Firefox's unfinished downloads use that
            # in the same folder, and leftovers of ours are cleared at start.
            part = dest + PART
            last = 0.0
            try:
                with open(part, "wb") as f:
                    left = n
                    while left > 0:
                        if ses["cancelled"]:
                            raise ConnectionAbortedError
                        chunk = self.rfile.read(min(256 * 1024, left))
                        if not chunk:
                            raise ConnectionAbortedError
                        f.write(chunk)
                        left -= len(chunk)
                        ses["received"] += len(chunk)
                        ses["t"] = time.time()
                        now = time.time()
                        if now - last > 0.15:
                            emit({"event": "progress", "id": ses["rid"], "received": ses["received"], "total": ses["total"]})
                            last = now
                os.rename(part, dest)
            except (OSError, ConnectionAbortedError):
                try:
                    os.unlink(part)
                except OSError:
                    pass
                if not ses["cancelled"]:
                    ses["cancelled"] = True
                    emit({"event": "cancelled", "id": ses["rid"]})
                self.close_connection = True
                return self.reply(500, {"message": "Cancelled"}) if not self.wfile.closed else None
            ses["done"].add(fid)
            ses["paths"].append(dest)
            self.reply(200)
            if len(ses["done"]) == len(ses["files"]):
                ses["finished"] = True
                emit({"event": "done", "id": ses["rid"], "paths": ses["paths"]})

    tls = server_tls()

    class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
        daemon_threads = True
        allow_reuse_address = True

        # TLS per connection, in its own thread (a slow handshake mustn't
        # hold up the accept loop).
        def finish_request(self, request, client_address):
            try:
                request = tls(request)
            except Exception:
                request.close()
                return
            self.RequestHandlerClass(request, client_address, self)

    try:
        httpd = Server(("0.0.0.0", PORT), Handler)
    except OSError:
        emit({"event": "error", "error": "port"})
        sys.exit(3)

    threading.Thread(target=stdin_loop, daemon=True).start()

    # Multicast: answer announcements (register with them over HTTPS, UDP
    # reply as the fallback), and report every device heard as a peer.
    def mcast_loop():
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        try:
            sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEPORT, 1)
        except OSError:
            pass
        sock.bind(("", PORT))
        for ip in own:
            try:
                sock.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, socket.inet_aton(GROUP) + socket.inet_aton(ip))
            except OSError:
                pass
        while True:
            data, (ip, _) = sock.recvfrom(65535)
            try:
                d = json.loads(data)
            except ValueError:
                continue
            if not isinstance(d, dict) or d.get("fingerprint") == FINGERPRINT or ip in own:
                continue
            peer(ip, d)
            if d.get("announce") or d.get("announcement"):
                threading.Thread(target=answer, args=(ip, d), daemon=True).start()

    def answer(ip, d):
        try:
            c = conn(ip, int(d.get("port") or PORT), d.get("protocol") or "https", 3)
            c.request("POST", API + "/register", json.dumps(me), {"Content-Type": "application/json"})
            c.getresponse().read()
            return
        except (OSError, http.client.HTTPException):
            pass
        multicast(dict(me, announce=False))

    def multicast(msg):
        raw = json.dumps(msg).encode()
        for ip in own:
            try:
                s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM, socket.IPPROTO_UDP)
                s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)
                s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, socket.inet_aton(ip))
                s.sendto(raw, (GROUP, PORT))
                s.close()
            except OSError:
                pass

    threading.Thread(target=mcast_loop, daemon=True).start()
    multicast(dict(me, announce=True))
    emit({"event": "ready", "alias": me["alias"]})
    httpd.serve_forever()

if __name__ == "__main__":
    a = sys.argv[1:]
    if a and a[0] == "discover":
        discover(float(a[1]) if len(a) > 1 else 4)
    elif len(a) >= 2 and a[0] == "serve":
        serve(os.path.expanduser(a[1]))
    elif len(a) >= 5 and a[0] == "send":
        sys.exit(send(a[1], int(a[2]), a[3], a[4:]))
    else:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
