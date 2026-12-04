#!/usr/bin/env python3
"""The network probes of `./zebrunner.sh doctor`, the same on Linux and macOS (the standard library only).

resolve <host>           the IPv4 addresses of the host, one per line; fails when it is not resolved
tcp <host> <port> [sec]  connects to the port; fails with the reason when it cannot
source <address>         the address of this host the connections to the address go from (its route)
local <address>          succeeds when the address is one of this host
kind <address>           loopback, private or public
scope <host>...          a line per host: <host> private, <host> public <address> or <host> unresolved; succeeds when
                         every address of every host is private (README.md#wireguard-tunnel)
"""

import ipaddress
import socket
import sys


def resolve(host):
    addresses = sorted({info[4][0] for info in socket.getaddrinfo(host, None, socket.AF_INET, socket.SOCK_STREAM)})
    print("\n".join(addresses))


def tcp(host, port, timeout="5"):
    with socket.create_connection((host, int(port)), timeout=float(timeout)):
        pass


def source(address):
    # a UDP socket sends nothing on connect, it only takes the route to the address
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.connect((address, 9))
        print(sock.getsockname()[0])


def local(address):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind((address, 0))


def kind(address):
    ip = ipaddress.ip_address(address)
    if ip.is_loopback:
        print("loopback")
    elif ip.is_private:
        print("private")
    else:
        print("public")


# the networks a node may talk to MCloud in without the WireGuard tunnel: RFC 1918, the shared address space of
# RFC 6598, the loopback, the link-local and the unique local IPv6 addresses (not the documentation ranges, which Python
# counts as private)
PRIVATE_NETWORKS = [
    ipaddress.ip_network(network)
    for network in (
        "10.0.0.0/8",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "100.64.0.0/10",
        "127.0.0.0/8",
        "169.254.0.0/16",
        "::1/128",
        "fe80::/10",
        "fc00::/7",
    )
]


def is_private(address):
    ip = ipaddress.ip_address(address.split("%", 1)[0])
    if ip.version == 6 and ip.ipv4_mapped:
        ip = ip.ipv4_mapped
    return any(ip.version == network.version and ip in network for network in PRIVATE_NETWORKS)


def addresses_of(host):
    try:
        return sorted({info[4][0] for info in socket.getaddrinfo(host, None, socket.AF_UNSPEC, socket.SOCK_STREAM)})
    except (OSError, UnicodeError):
        return []


def scope(*hosts):
    private = True
    for host in hosts:
        addresses = addresses_of(host) if host else []
        public = [address for address in addresses if not is_private(address)]
        if not addresses:
            print(host + " unresolved")
            private = False
        elif public:
            print(host + " public " + public[0])
            private = False
        else:
            print(host + " private")
    if not private:
        raise SystemExit(1)


def main():
    commands = {"resolve": resolve, "tcp": tcp, "source": source, "local": local, "kind": kind, "scope": scope}
    if len(sys.argv) < 3 or sys.argv[1] not in commands:
        print(__doc__, file=sys.stderr)
        return 2
    try:
        commands[sys.argv[1]](*sys.argv[2:])
    except (OSError, ValueError) as err:
        print(getattr(err, "strerror", None) or str(err) or type(err).__name__, file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
