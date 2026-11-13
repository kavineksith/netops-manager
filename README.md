# netops-manager

A single-file Bash utility for network operations: inspection, diagnostics,
monitoring and reporting.

> **WARNING:** use only on systems and networks you own or are authorised to test.
> See WARNING.md and DISCLAIMER.md.

## Features
- Interfaces, routes, ARP/NDP, listening sockets, connection summary
- Ping, traceroute, DNS lookups, TCP port checks (capped at 100 ports per run)
- Bandwidth sampling, HTTP timing, TLS certificate expiry checks
- Multi-host up/down monitor and a full text report
- Read-only firewall status (ufw, nft, iptables)

## Quick start
```bash
chmod +x netops-manager.sh
./netops-manager.sh info
./netops-manager.sh ping example.com 5
./netops-manager.sh dns example.com MX
./netops-manager.sh port 192.168.1.10 22,80,443
./netops-manager.sh bandwidth eth0 5
./netops-manager.sh tls example.com
./netops-manager.sh monitor -f examples/hosts.txt
./netops-manager.sh report
```

## Documentation
See docs/ for usage, diagnostics, DNS and TLS, monitoring and firewall notes.

## License
MIT - see LICENSE.
