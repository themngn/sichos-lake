#!/usr/bin/env python3
"""DNS for Settings > DNS and the Control Center's Wi-Fi page (modules/DnsSettings.qml).

  dns.py apply off                 every connection this changed back to
                                   NetworkManager's defaults (not in the UI:
                                   for taking it all out)
  dns.py apply [--dnssec] auto     the network's own DNS, over TLS when the
                                   server offers it (opportunistic)
  dns.py apply [--dnssec] strict HOST [IP..]
                                   every connected Wi-Fi/Ethernet connection
                                   on that resolver, DNS over TLS required;
                                   no IPs = HOST's own addresses, looked up now
  dns.py apply [--dnssec] https HOST|URL [IP..]
                                   the same, but DNS over HTTPS through a local
                                   dnscrypt-proxy (see below); HOST means
                                   https://HOST/dns-query
  --dnssec: connection.dnssec yes with a provider (they all serve signed
  answers), allow-downgrade with auto -- a router's resolver often strips
  the signatures, and `yes` there would fail every lookup.
  dns.py status                    one JSON line: what systemd-resolved really
                                   uses on the default-route links
  dns.py test                      one JSON line: a fresh lookup's time and
                                   whether it travelled encrypted and signed

Per connection (ipv4/ipv6.dns as "IP#name", ignore-auto-dns,
connection.dns-over-tls), then `nmcli device reapply` -- no reconnect, and
only when something actually changed: DnsSettings re-runs `apply` on every
connect line `nmcli monitor` prints, a reapply included, so an unchanged
connection must not be reapplied or it loops. Not NetworkManager's global
DNS, which would have covered every network at once: over D-Bus
(GlobalDnsConfiguration) it rejects the dns+tls:// and "IP#name" forms -- the
call succeeds and the setting comes back empty -- and even a plain IP that it
did keep never reached systemd-resolved's links here (NM 1.58).
Only connections with ipv4.method auto: the hotspot (shared) and VPNs keep
their own DNS. Every connection this changes is recorded in
$XDG_STATE_HOME/sichos/dns-connections, so `off` puts back exactly those --
saved networks that aren't connected right now included -- and not a DNS
server someone set on a connection by hand.

strict first checks HOST answers a TLS handshake on port 853 with a valid
certificate for that name, and changes nothing (exit 3) if it doesn't:
with DNS over TLS required, an unreachable resolver isn't a fallback to
plain DNS but no DNS at all. Seen live: a router here hands out Mullvad's
194.242.2.4, which that network can't reach on any port. https checks the
same way: a real query, over HTTPS on 443.

DNS over HTTPS: systemd-resolved only speaks DNS over TLS (systemd 262), so
`https` runs dnscrypt-proxy as a transient user unit (sichos-doh, Restart=
always) on 127.0.0.1:5300, with the provider as static sdns:// stamps
carrying its IPs (no bootstrap resolver, no downloaded server list), and
points the connections at it as "dns+udp://127.0.0.1:5300" -- NM refuses a
plain "IP:port" but takes the URI, and passes the port on to resolved. The
connection's own DoT is off (0) there: resolved talks plain DNS to the local
proxy, which does the HTTPS; DNSSEC is still validated by resolved. The
unit isn't enabled: DnsSettings re-applies at every shell start, which
starts it again after a login. Every other mode stops it.
"""
import base64
import ipaddress
import json
import os
import shutil
import re
import socket
import ssl
import subprocess
import sys
import time

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
                     "sichos", "dns-connections")
DOH_UNIT = "sichos-doh"
DOH_LISTEN = "127.0.0.1:5300"
DOH_DIR = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", "sichos-doh")
FIELDS = "ipv4.dns,ipv6.dns,ipv4.ignore-auto-dns,ipv6.ignore-auto-dns,connection.dns-over-tls,connection.dnssec"


def nmcli(*args, check=True):
    r = subprocess.run(["nmcli", *args], capture_output=True, text=True)
    if check and r.returncode != 0:
        raise RuntimeError(r.stderr.strip().splitlines()[-1] if r.stderr.strip() else "nmcli failed")
    return r.stdout


def fail(msg, code=1):
    print(msg, file=sys.stderr)
    sys.exit(code)


def managed_conns():
    """Active Wi-Fi/Ethernet connections that take their address from DHCP."""
    out = []
    for line in nmcli("-t", "-f", "UUID,TYPE", "connection", "show", "--active").splitlines():
        uuid, _, ctype = line.partition(":")
        if ctype not in ("802-11-wireless", "802-3-ethernet"):
            continue
        if nmcli("-g", "ipv4.method", "connection", "show", uuid).strip() == "auto":
            out.append(uuid)
    return out


def signature(uuid):
    return nmcli("-g", FIELDS, "connection", "show", uuid, check=False)


def reapply(uuid):
    devs = nmcli("-g", "GENERAL.DEVICES", "connection", "show", uuid, check=False).strip()
    for dev in filter(None, devs.split(",")):
        nmcli("device", "reapply", dev, check=False)


def is_active(uuid):
    return uuid in nmcli("-t", "-f", "UUID", "connection", "show", "--active").split()


def modify(uuid, settings):
    """Apply settings; reapply the device only if they changed anything."""
    before = signature(uuid)
    nmcli("connection", "modify", uuid, *settings)
    if signature(uuid) != before and is_active(uuid):
        reapply(uuid)


def load_state():
    try:
        with open(STATE) as f:
            return [l.strip() for l in f if l.strip()]
    except OSError:
        return []


def save_state(uuids):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        f.write("".join(u + "\n" for u in sorted(set(uuids))))


RESET = ["ipv4.dns", "", "ipv6.dns", "", "ipv4.ignore-auto-dns", "no",
         "ipv6.ignore-auto-dns", "no", "connection.dns-over-tls", "-1",
         "connection.dnssec", "default"]


def legacy_conns():
    """Connections the old dns.sh set (Mullvad only, before the state file)."""
    out = []
    for uuid in nmcli("-t", "-f", "UUID", "connection", "show").split():
        if re.search(r"#[a-z.]*dns\.mullvad\.net", nmcli("-g", "ipv4.dns", "connection", "show", uuid, check=False)):
            out.append(uuid)
    return out


def reset(uuids):
    """These connections back to DHCP DNS; returns the ones that failed."""
    known = set(nmcli("-t", "-f", "UUID", "connection", "show").split())
    left = []
    for uuid in uuids:
        if uuid not in known:
            continue  # forgotten network
        try:
            modify(uuid, RESET)
        except RuntimeError as e:
            print(e, file=sys.stderr)
            left.append(uuid)
    return left


def apply_off():
    """Every connection this ever changed back to DHCP DNS."""
    doh_stop()
    left = reset(sorted(set(load_state()) | set(legacy_conns())))
    save_state(left)
    return 1 if left else 0


def apply_conns(settings):
    """settings on every managed connection now up; the ones set before
    (another network, for another mode) back to DHCP -- in one modify each,
    so a connection already right isn't touched (see the header)."""
    done, rc = [], 0
    for uuid in managed_conns():
        try:
            modify(uuid, settings)
            done.append(uuid)
        except RuntimeError as e:
            print(e, file=sys.stderr)
            rc = 1
    left = reset([u for u in set(load_state()) | set(legacy_conns()) if u not in done])
    save_state(done + left)
    return 1 if (rc or left) else 0


def apply_auto(dnssec):
    """The network's own servers, DNS over TLS when they offer it."""
    doh_stop()
    return apply_conns(["ipv4.dns", "", "ipv6.dns", "", "ipv4.ignore-auto-dns", "no",
                        "ipv6.ignore-auto-dns", "no", "connection.dns-over-tls", "1",
                        "connection.dnssec", "allow-downgrade" if dnssec else "default"])


def lookup(host):
    try:
        infos = socket.getaddrinfo(host, 853, type=socket.SOCK_STREAM)
    except socket.gaierror:
        fail(f"Couldn't find {host}", 3)
    seen = []
    for info in infos:
        ip = info[4][0]
        if ip not in seen:
            seen.append(ip)
    return seen


def tls_ok(ip, host, timeout=4):
    """(answered, why not) for a DNS-over-TLS handshake with ip as host."""
    try:
        ctx = ssl.create_default_context()
        with socket.create_connection((ip, 853), timeout=timeout) as s:
            with ctx.wrap_socket(s, server_hostname=host):
                return True, ""
    except ssl.SSLCertVerificationError as e:
        return False, f"{ip} isn't {host} (its certificate is for another name)"
    except (OSError, ssl.SSLError):
        return False, ""


def apply_strict(host, ips, dnssec):
    host = host.strip().lower().rstrip(".")
    if not re.fullmatch(r"[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+", host):
        fail(f"“{host}” isn't a hostname", 3)
    if not ips:
        ips = lookup(host)
    v4, v6 = [], []
    for ip in ips:
        try:
            (v6 if ipaddress.ip_address(ip).version == 6 else v4).append(ip)
        except ValueError:
            fail(f"“{ip}” isn't an IP address", 3)
    # Any one address answering is enough: resolved moves between them. The
    # IPv4 ones first, as there's often no IPv6 route at all.
    reason = ""
    for ip in v4 + v6:
        ok, why = tls_ok(ip, host)
        if ok:
            break
        reason = reason or why
    else:
        fail(reason or f"Can't reach {host} over DNS over TLS (port 853)", 3)

    doh_stop()
    # No IPv6 servers: still ignore the router's, or the RA/DHCPv6 ones
    # would sit beside it (and fail the required TLS).
    return apply_conns(["ipv4.dns", ",".join(f"{ip}#{host}" for ip in v4),
                        "ipv6.dns", ",".join(f"{ip}#{host}" for ip in v6),
                        "ipv4.ignore-auto-dns", "yes", "ipv6.ignore-auto-dns", "yes",
                        "connection.dns-over-tls", "2",
                        "connection.dnssec", "yes" if dnssec else "default"])


def split_ips(ips):
    v4, v6 = [], []
    for ip in ips:
        try:
            (v6 if ipaddress.ip_address(ip).version == 6 else v4).append(ip)
        except ValueError:
            fail(f"“{ip}” isn't an IP address", 3)
    return v4, v6


def dns_query(name="example.com"):
    """A wire-format A query (id 0, as RFC 8484 asks for HTTP caching)."""
    q = b"\x00\x00\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00"
    for label in name.split("."):
        q += bytes([len(label)]) + label.encode()
    return q + b"\x00\x00\x01\x00\x01"


def doh_ok(ip, host, path, timeout=5):
    """(answered, why not) for one DNS-over-HTTPS query to ip as host."""
    q = base64.urlsafe_b64encode(dns_query()).decode().rstrip("=")
    try:
        ctx = ssl.create_default_context()
        with socket.create_connection((ip, 443), timeout=timeout) as s:
            with ctx.wrap_socket(s, server_hostname=host) as t:
                t.sendall((f"GET {path}?dns={q} HTTP/1.1\r\nHost: {host}\r\n"
                           "Accept: application/dns-message\r\nConnection: close\r\n\r\n").encode())
                head = t.recv(4096).decode("latin-1")
    except ssl.SSLCertVerificationError:
        return False, f"{ip} isn't {host} (its certificate is for another name)"
    except (OSError, ssl.SSLError):
        return False, ""
    if not re.match(r"HTTP/1\.[01] 200", head):
        return False, f"{host} doesn't answer DNS over HTTPS at {path}"
    return True, ""


def stamp(ip, host, path):
    """A DoH sdns:// stamp (dnscrypt.info/stamps-specifications): protocol
    0x02, props (DNSSEC), LP(addr), VLP(no cert hashes), LP(host), LP(path)."""
    lp = lambda b: bytes([len(b)]) + b
    addr = f"[{ip}]" if ":" in ip else ip
    raw = (b"\x02" + (1).to_bytes(8, "little") + lp(addr.encode()) + b"\x00"
           + lp(host.encode()) + lp(path.encode()))
    return "sdns://" + base64.urlsafe_b64encode(raw).decode().rstrip("=")


def doh_ips():
    """The servers in the running proxy's config (decoded from its stamps)."""
    try:
        with open(os.path.join(DOH_DIR, "dnscrypt-proxy.toml")) as f:
            stamps = re.findall(r"sdns://([A-Za-z0-9_-]+)", f.read())
    except OSError:
        return []
    out = []
    for st in stamps:
        raw = base64.urlsafe_b64decode(st + "=" * (-len(st) % 4))
        out.append(raw[10:10 + raw[9]].decode().strip("[]"))
    return out


def doh_active():
    return subprocess.run(["systemctl", "--user", "is-active", "--quiet", DOH_UNIT]).returncode == 0


def doh_stop():
    if doh_active():
        subprocess.run(["systemctl", "--user", "stop", DOH_UNIT], capture_output=True)


def doh_start(host, path, ips):
    names = [f"sichos-{i}" for i in range(len(ips))]
    conf = (f"listen_addresses = ['{DOH_LISTEN}']\n"
            f"server_names = [{', '.join(repr(n) for n in names)}]\n"
            "ipv4_servers = true\nipv6_servers = true\ndnscrypt_servers = false\ndoh_servers = true\n"
            "require_dnssec = false\nrequire_nolog = false\nrequire_nofilter = false\n"
            # resolved caches; the probe at start would ask 9.9.9.9 in the clear
            "cache = false\nnetprobe_timeout = 0\nlb_strategy = 'p2'\nlog_level = 2\n\n[static]\n"
            + "".join(f"  [static.'{n}']\n  stamp = '{stamp(ip, host, path)}'\n" for n, ip in zip(names, ips)))
    os.makedirs(DOH_DIR, exist_ok=True)
    path_conf = os.path.join(DOH_DIR, "dnscrypt-proxy.toml")
    try:
        with open(path_conf) as f:
            same = f.read() == conf
    except OSError:
        same = False
    if same and doh_active():
        return
    with open(path_conf, "w") as f:
        f.write(conf)
    doh_stop()
    subprocess.run(["systemctl", "--user", "reset-failed", DOH_UNIT], capture_output=True)
    r = subprocess.run(["systemd-run", "--user", "--quiet", f"--unit={DOH_UNIT}", "--collect",
                        "-p", "Restart=always", "-p", "RestartSec=2",
                        "dnscrypt-proxy", "-config", path_conf], capture_output=True, text=True)
    if r.returncode != 0:
        fail("Couldn't start dnscrypt-proxy: " + (r.stderr.strip().splitlines() or ["?"])[-1])
    # Up once it answers, so the connections don't point at nothing
    addr, port = DOH_LISTEN.rsplit(":", 1)
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        try:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as u:
                u.settimeout(1)
                u.sendto(dns_query(), (addr, int(port)))
                if u.recv(512):
                    return
        except OSError:
            time.sleep(0.3)
    doh_stop()
    fail("dnscrypt-proxy didn't start answering", 3)


def apply_https(target, ips, dnssec):
    target = target.strip()
    m = re.fullmatch(r"https://([^/:]+)(/[^?#]*)?", target)
    host, path = (m.group(1), m.group(2) or "/dns-query") if m else (target, "/dns-query")
    host = host.lower().rstrip(".")
    if not re.fullmatch(r"[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+", host):
        fail(f"“{target}” isn't a hostname or https:// address", 3)
    if not shutil.which("dnscrypt-proxy"):
        fail("DNS over HTTPS needs dnscrypt-proxy (sudo dnf install dnscrypt-proxy)", 3)
    if not ips:
        ips = lookup(host)
    v4, v6 = split_ips(ips)
    reason = ""
    for ip in v4 + v6:
        ok, why = doh_ok(ip, host, path)
        if ok:
            break
        reason = reason or why
    else:
        fail(reason or f"Can't reach {host} over DNS over HTTPS (port 443)", 3)
    doh_start(host, path, v4 + v6)
    return apply_conns(["ipv4.dns", f"dns+udp://{DOH_LISTEN}", "ipv6.dns", "",
                        "ipv4.ignore-auto-dns", "yes", "ipv6.ignore-auto-dns", "yes",
                        "connection.dns-over-tls", "0",
                        "connection.dnssec", "yes" if dnssec else "default"])



def resolved_links():
    r = subprocess.run(["resolvectl", "status", "--json=short"], capture_output=True, text=True)
    try:
        return json.loads(r.stdout)
    except ValueError:
        return []


def status():
    links = []
    for l in resolved_links():
        if not l.get("ifname") or not l.get("defaultRoute"):
            continue
        servers = []
        for s in l.get("servers", []):
            servers.append({"ip": s.get("addressString", ""), "name": s.get("serverName", "")})
        cur = l.get("currentServer") or {}
        # On the local DoH proxy: "https" (resolved itself sees plain DNS to
        # a loopback address); its servers are the proxy's.
        dot = l.get("dnsOverTLS", "no")
        if any(f"{s.get('addressString')}:{s.get('port')}" == DOH_LISTEN for s in l.get("servers", [])) and doh_active():
            dot = "https"
            servers = [{"ip": ip, "name": ""} for ip in doh_ips()]
        links.append({"ifname": l["ifname"], "dot": dot, "dnssec": l.get("dnssec", "no"),
                      "current": cur.get("addressString", ""), "currentName": cur.get("serverName", ""),
                      "servers": servers})
    print(json.dumps({"links": links}))


def test():
    name = "example.com"
    t = time.monotonic()
    r = subprocess.run(["resolvectl", "query", "--cache=no", "--legend=yes", name],
                       capture_output=True, text=True, timeout=20)
    ms = round((time.monotonic() - t) * 1000)
    out = r.stdout + r.stderr
    m = re.search(r"in ([\d.]+)ms", out)
    enc = re.search(r"encrypted transport: (yes|no)", out)
    # Through the DoH proxy resolved's own hop is plain loopback; the
    # proxy's is HTTPS
    via_doh = doh_active() and f"dns+udp://{DOH_LISTEN}" in "".join(
        nmcli("-g", "ipv4.dns", "connection", "show", u, check=False) for u in managed_conns()).replace("\\", "")
    signed = re.search(r"authenticated: (yes|no)", out)
    print(json.dumps({"ok": r.returncode == 0, "name": name,
                      "ms": round(float(m.group(1))) if m else ms,
                      "encrypted": via_doh or (enc.group(1) == "yes" if enc else False),
                      "signed": signed.group(1) == "yes" if signed else False,
                      "error": "" if r.returncode == 0 else (out.strip().splitlines() or ["Lookup failed"])[-1]}))


def main(argv):
    if argv[:1] == ["apply"]:
        args = argv[1:]
        dnssec = "--dnssec" in args
        args = [a for a in args if a != "--dnssec"]
        try:
            if args[:1] == ["off"]:
                return apply_off()
            if args[:1] == ["auto"]:
                return apply_auto(dnssec)
            if args[:1] == ["strict"] and len(args) >= 2:
                return apply_strict(args[1], [a for a in args[2:] if a], dnssec)
            if args[:1] == ["https"] and len(args) >= 2:
                return apply_https(args[1], [a for a in args[2:] if a], dnssec)
        except RuntimeError as e:
            fail(str(e))
    if argv[:1] == ["status"]:
        return status()
    if argv[:1] == ["test"]:
        return test()
    fail("usage: dns.py apply off | apply [--dnssec] auto|strict HOST [IP...]|https HOST|URL [IP...] | status | test", 2)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]) or 0)
