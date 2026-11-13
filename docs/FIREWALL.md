# Firewall and reports

`firewall` only reads status from ufw, nft or iptables (first one found); it never changes rules.
Root is usually needed. `report` writes a `chmod 600` text file combining system, routes,
neighbours, sockets and firewall status. Treat it as sensitive.
