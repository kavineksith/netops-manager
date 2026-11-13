# Monitoring

- `monitor host1 host2` or `monitor -f file` pings each host once and prints UP/DOWN and RTT.
  It exits non-zero if any host is down, so it works in cron jobs.
- `bandwidth [iface] [secs]` samples `/proc/net/dev` and prints average download and upload rate.
- `http <url>` prints status and DNS/connect/TLS/first-byte timings.
