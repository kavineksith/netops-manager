#!/usr/bin/env bash
# =============================================================================
# netops-manager.sh - network operations management and diagnostics utility
# -----------------------------------------------------------------------------
# DESCRIPTION
#   Read-only network inspection and troubleshooting in one Bash script:
#   interfaces, routes, DNS, ping, traceroute, TCP port checks, listening
#   sockets, bandwidth sampling, HTTP and TLS checks, host monitoring,
#   firewall status and a full text report.
#
# REQUIRES  : bash >= 4, iproute2 (ip, ss), coreutils, awk, sed
# OPTIONAL  : ping, traceroute/tracepath, dig/host, curl, openssl,
#             ufw/nft/iptables (firewall command, usually needs root)
# LICENSE   : MIT (see LICENSE)
# WARNING   : Only test hosts and networks you own or are authorised to test.
#             Read WARNING.md and DISCLAIMER.md before use.
# USAGE     : ./netops-manager.sh help
# =============================================================================

set -euo pipefail

readonly VERSION="1.0.0"
readonly SCRIPT_NAME="$(basename "$0")"
readonly MAX_PORTS=100          # safety cap for one port-check run
readonly DEFAULT_TIMEOUT=3      # seconds

# ----------------------------------------------------------------------------
# Helpers
# ----------------------------------------------------------------------------
log()  { printf '[INFO] %s\n' "$*" >&2; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die()  { printf '[ERROR] %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }
need() { have "$1" || die "Missing dependency: $1"; }
section() { printf '\n=== %s ===\n' "$*"; }

# valid_host <host>: letters, digits, dot, dash, colon (IPv6) only.
valid_host() { [[ "${1:-}" =~ ^[A-Za-z0-9._:-]+$ ]] || die "Invalid host: ${1:-<empty>}"; }

# is_uint <value>: true for non-negative integers.
is_uint() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

# human_bytes <n>: 1536 -> "1.5 KiB".
human_bytes() {
  awk -v b="${1:-0}" 'BEGIN{split("B KiB MiB GiB TiB",u," ");i=1;while(b>=1024&&i<5){b/=1024;i++}printf "%.1f %s",b,u[i]}'
}

# default_iface: interface holding the default route.
default_iface() { ip route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}'; }

# ----------------------------------------------------------------------------
# Inspection
# ----------------------------------------------------------------------------
cmd_info() {
  section "System"
  printf 'Host     : %s\nKernel   : %s\nUptime   : %s\n' "$(hostname)" "$(uname -sr)" "$(uptime -p 2>/dev/null || uptime)"
  section "Default route"
  ip route show default 2>/dev/null || echo "none"
  section "DNS resolvers"
  grep -E '^(nameserver|search)' /etc/resolv.conf 2>/dev/null || echo "none"
  cmd_ifaces
}

cmd_ifaces() {
  need ip; section "Interfaces"
  ip -br addr 2>/dev/null || ip addr
  section "Link state"
  ip -br link 2>/dev/null || true
}

cmd_routes() { need ip; section "IPv4 routes"; ip -4 route; section "IPv6 routes"; ip -6 route 2>/dev/null || true; }

cmd_arp() { need ip; section "Neighbours (ARP/NDP)"; ip neigh; }

cmd_listen() { need ss; section "Listening sockets"; ss -tulnH 2>/dev/null | awk '{print $1, $5}' | sort -u | column -t 2>/dev/null || ss -tuln; }

cmd_conns() { need ss; section "Connection summary"; ss -s; section "Established TCP"; ss -tnH state established 2>/dev/null | head -50 || true; }

# ----------------------------------------------------------------------------
# Reachability
# ----------------------------------------------------------------------------
cmd_ping() {  # ping <host> [count]
  local host="${1:-}" count="${2:-4}"; valid_host "$host"; is_uint "$count" && (( count >= 1 && count <= 100 )) || die "count must be 1..100"
  need ping; ping -c "$count" -W 2 "$host"
}

cmd_trace() {  # trace <host>
  local host="${1:-}"; valid_host "$host"
  if have traceroute; then traceroute -w 2 -m 20 "$host"
  elif have tracepath; then tracepath "$host"
  elif have mtr; then mtr -rwc 5 "$host"
  else die "Install traceroute, tracepath or mtr"; fi
}

cmd_dns() {  # dns <name> [type] [server]
  local name="${1:-}" type="${2:-A}" server="${3:-}"; valid_host "$name"
  [[ "$type" =~ ^[A-Za-z]+$ ]] || die "Invalid record type"
  [[ -z "$server" ]] || valid_host "$server"
  if have dig; then dig +noall +answer +stats ${server:+@"$server"} "$name" "$type"
  elif have host; then host -t "$type" "$name" ${server:+"$server"}
  elif have getent; then getent hosts "$name" || die "No answer for $name"
  else die "Install dig (dnsutils/bind-utils) or host"; fi
}

# expand_ports <spec>: "22,80,8000-8003" -> one port per line (capped).
expand_ports() {
  local spec="$1" part a b out=() p
  IFS=',' read -ra parts <<<"$spec"
  for part in "${parts[@]}"; do
    if [[ "$part" =~ ^([0-9]+)-([0-9]+)$ ]]; then a=${BASH_REMATCH[1]}; b=${BASH_REMATCH[2]}
    elif is_uint "$part"; then a=$part; b=$part
    else die "Bad port spec: $part"; fi
    (( a >= 1 && b <= 65535 && a <= b )) || die "Port out of range: $part"
    for (( p = a; p <= b; p++ )); do out+=("$p"); done
  done
  (( ${#out[@]} <= MAX_PORTS )) || die "Too many ports (max $MAX_PORTS per run)"
  printf '%s\n' "${out[@]}"
}

cmd_port() {  # port <host> <ports> [timeout]
  local host="${1:-}" spec="${2:-}" t="${3:-$DEFAULT_TIMEOUT}" p rc=0
  valid_host "$host"; [[ -n "$spec" ]] || die "Usage: $SCRIPT_NAME port <host> <ports e.g. 22,80,8000-8010> [timeout]"
  is_uint "$t" || die "timeout must be a number"; need timeout
  printf '%-8s %s\n' PORT STATE
  while read -r p; do
    if timeout "$t" bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$host" "$p" 2>/dev/null
    then printf '%-8s %s\n' "$p" open
    else printf '%-8s %s\n' "$p" closed/filtered; rc=1; fi
  done < <(expand_ports "$spec")
  return 0
}

# ----------------------------------------------------------------------------
# Performance
# ----------------------------------------------------------------------------
cmd_bandwidth() {  # bandwidth [iface] [seconds]
  local iface="${1:-$(default_iface)}" secs="${2:-3}" r1 t1 r2 t2
  [[ -n "$iface" ]] || die "No interface given and no default route found"
  is_uint "$secs" && (( secs >= 1 && secs <= 60 )) || die "seconds must be 1..60"
  read_bytes() { sed 's/:/ /' /proc/net/dev | awk -v i="$iface" '$1==i{print $2, $10}'; }
  read -r r1 t1 < <(read_bytes); [[ -n "${r1:-}" ]] || die "Interface not found: $iface"
  sleep "$secs"
  read -r r2 t2 < <(read_bytes)
  printf 'Interface : %s (sampled %ss)\nDownload  : %s/s\nUpload    : %s/s\n' "$iface" "$secs" \
    "$(human_bytes $(( (r2 - r1) / secs )))" "$(human_bytes $(( (t2 - t1) / secs )))"
}

cmd_http() {  # http <url>
  local url="${1:-}"; [[ "$url" =~ ^https?://[A-Za-z0-9._:/?=\&%~#@+,-]+$ ]] || die "Usage: $SCRIPT_NAME http <http(s)://url>"
  need curl
  curl -sS -o /dev/null --max-time 15 -L -w \
'URL        : %{url_effective}
Status     : %{http_code}
Remote IP  : %{remote_ip}
DNS        : %{time_namelookup}s
Connect    : %{time_connect}s
TLS        : %{time_appconnect}s
First byte : %{time_starttransfer}s
Total      : %{time_total}s
Size       : %{size_download} bytes
' "$url"
}

cmd_tls() {  # tls <host> [port]
  local host="${1:-}" port="${2:-443}"; valid_host "$host"; is_uint "$port" || die "bad port"
  need openssl; need timeout
  local pem end epoch now days
  pem=$(timeout 10 openssl s_client -servername "$host" -connect "$host:$port" </dev/null 2>/dev/null | openssl x509 2>/dev/null) \
    || die "Could not fetch certificate from $host:$port"
  openssl x509 -noout -subject -issuer -dates <<<"$pem"
  end=$(openssl x509 -noout -enddate <<<"$pem" | cut -d= -f2)
  epoch=$(date -d "$end" +%s 2>/dev/null || true); now=$(date +%s)
  if [[ -n "$epoch" ]]; then days=$(( (epoch - now) / 86400 ))
    (( days < 0 )) && warn "Certificate EXPIRED ${days#-} days ago" || log "Certificate valid for $days more days"
    (( days >= 0 && days < 14 )) && warn "Certificate expires in under 14 days"
  fi
}

cmd_monitor() {  # monitor <host...>   or   monitor -f hostsfile
  local hosts=() h
  if [[ "${1:-}" == "-f" ]]; then
    [[ -f "${2:-}" ]] || die "Hosts file not found: ${2:-}"
    while IFS= read -r h; do h="${h%%#*}"; h="${h//[[:space:]]/}"; [[ -n "$h" ]] && hosts+=("$h"); done < "$2"
  else hosts=("$@"); fi
  (( ${#hosts[@]} )) || die "Usage: $SCRIPT_NAME monitor <host...> | -f file"
  need ping
  printf '%-30s %-6s %s\n' HOST STATE RTT
  local down=0 out rtt
  for h in "${hosts[@]}"; do
    valid_host "$h"
    if out=$(ping -c1 -W2 "$h" 2>/dev/null); then
      rtt=$(grep -o 'time=[0-9.]* ms' <<<"$out" | cut -d= -f2)
      printf '%-30s %-6s %s\n' "$h" UP "${rtt:--}"
    else printf '%-30s %-6s %s\n' "$h" DOWN "-"; down=$((down + 1)); fi
  done
  (( down == 0 )) || { warn "$down host(s) down"; return 1; }
}

# ----------------------------------------------------------------------------
# Firewall (read-only) and report
# ----------------------------------------------------------------------------
cmd_firewall() {
  section "Firewall status (read-only)"
  if have ufw; then ufw status verbose 2>&1 || warn "ufw needs root"
  elif have nft; then nft list ruleset 2>&1 | head -80 || warn "nft needs root"
  elif have iptables; then iptables -S 2>&1 | head -80 || warn "iptables needs root"
  else echo "No ufw, nft or iptables found"; fi
}

cmd_report() {  # report [file]
  local file="${1:-netops-report-$(date +%Y%m%d-%H%M%S).txt}"
  { echo "netops-manager report - $(date -Is)"
    cmd_info || true; cmd_routes || true; cmd_arp || true
    cmd_listen || true; cmd_conns || true; cmd_firewall || true
  } > "$file" 2>&1
  chmod 600 "$file"; log "Report written to $file (may contain sensitive network details)"
}

# ----------------------------------------------------------------------------
# Help and dispatcher
# ----------------------------------------------------------------------------
usage() {
cat <<EOF
$SCRIPT_NAME v$VERSION - network operations management utility

 Inspect:   info | ifaces | routes | arp | listen | conns | firewall
 Reach:     ping <host> [count]      trace <host>
            dns <name> [type] [server]
            port <host> <ports> [timeout]     e.g. 22,80,8000-8010 (max $MAX_PORTS)
 Measure:   bandwidth [iface] [secs]  http <url>  tls <host> [port]
 Monitor:   monitor <host...> | -f hostsfile
 Report:    report [file]
 Other:     help | version

Use only on systems and networks you own or are authorised to test.
EOF
}

main() {
  local cmd="${1:-help}"; shift || true
  case "$cmd" in
    info) cmd_info ;;            ifaces) cmd_ifaces ;;       routes) cmd_routes ;;
    arp) cmd_arp ;;              listen) cmd_listen ;;       conns) cmd_conns ;;
    firewall) cmd_firewall ;;    ping) cmd_ping "$@" ;;      trace) cmd_trace "$@" ;;
    dns) cmd_dns "$@" ;;         port) cmd_port "$@" ;;      bandwidth) cmd_bandwidth "$@" ;;
    http) cmd_http "$@" ;;       tls) cmd_tls "$@" ;;        monitor) cmd_monitor "$@" ;;
    report) cmd_report "$@" ;;
    version|-v|--version) echo "$VERSION" ;;
    help|-h|--help) usage ;;
    *) usage; die "Unknown command: $cmd" ;;
  esac
}

main "$@"
