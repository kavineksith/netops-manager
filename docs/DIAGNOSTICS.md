# Diagnostics

- `info`, `ifaces`, `routes`, `arp`: local network state.
- `ping` (1-100 packets), `trace` (traceroute, tracepath or mtr).
- `port` checks TCP connect using bash `/dev/tcp` with a timeout; max 100 ports per run.
- `listen` and `conns` use `ss`.
