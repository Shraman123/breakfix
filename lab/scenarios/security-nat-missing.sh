EXPECT=nat-missing-snat; TRIAGE=(--url http://203.0.113.10/ --netns client --router r1)
RULE=(POSTROUTING -s 10.0.1.0/24 -o r1-out -j MASQUERADE)
setup() { add_ns client r1 server
  link client c0 10.0.1.2/24 r1 r1-lan 10.0.1.1/24; link r1 r1-out 203.0.113.1/24 server s0 203.0.113.10/24
  nsx client ip route add default via 10.0.1.1; nsx r1 sysctl -qw net.ipv4.ip_forward=1
  nsx r1 iptables -P FORWARD DROP
  nsx r1 iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
  nsx r1 iptables -A FORWARD -i r1-lan -j ACCEPT
  nsx r1 iptables -t nat -A "${RULE[@]}"; serve server 80; }
break_it() { nsx r1 iptables -t nat -D "${RULE[@]}"; }   # lost in a firewall change
check() { nsx client curl -sS -m 3 http://203.0.113.10/; }
evidence() { nsx r1 iptables -nvL FORWARD; nsx r1 iptables -t nat -nvL POSTROUTING; nsx r1 conntrack -L; capture server s0 6 'tcp port 80 or icmp'; }
fix() { nsx r1 iptables -t nat -A "${RULE[@]}"; nsx r1 conntrack -F; }
cleanup() { drop_topology; }
