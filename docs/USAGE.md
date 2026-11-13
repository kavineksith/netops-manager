# How to use netops-manager.sh

```bash
./netops-manager.sh info                       # system, routes, DNS, interfaces
./netops-manager.sh ping 1.1.1.1 5
./netops-manager.sh trace example.com
./netops-manager.sh dns example.com A 1.1.1.1
./netops-manager.sh port 10.0.0.5 22,80,8000-8010 2
./netops-manager.sh listen
./netops-manager.sh bandwidth eth0 5
./netops-manager.sh http https://example.com
./netops-manager.sh tls example.com 443
./netops-manager.sh monitor -f examples/hosts.txt
./netops-manager.sh firewall
./netops-manager.sh report my-report.txt
```

Exit codes: `0` success, non-zero on errors or when `monitor` finds a host down.
