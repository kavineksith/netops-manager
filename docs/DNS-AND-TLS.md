# DNS and TLS

- `dns <name> [type] [server]` uses dig, then host, then getent as fallbacks.
- `tls <host> [port]` prints subject, issuer, validity dates and warns when the
  certificate expires within 14 days or has expired.
