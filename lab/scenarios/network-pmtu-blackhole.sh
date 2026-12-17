EXPECT=pmtu-blackhole; TRIAGE=(--url http://10.0.3.2/big.bin --netns client)
setup() { topology; serve server 80; nsx r1 ip route add 10.0.3.0/24 via 10.0.2.2; nsx r2 ip route add 10.0.1.0/24 via 10.0.2.1; }
icmp() { for r in r1 r2; do nsx $r iptables "$1" OUTPUT -p icmp --icmp-type fragmentation-needed -j DROP; done; }
break_it() { # the WAN moves to a 1400-byte tunnel while "hardening" drops all ICMP errors
  nsx r1 ip link set r1-wan mtu 1400; nsx r2 ip link set r2-wan mtu 1400; icmp -A; }
check() { nsx client curl -sS -m 5 -o /dev/null -w '%{http_code}, %{size_download} bytes\n' http://10.0.3.2/big.bin; }
evidence() { echo "small page: $(nsx client curl -s -m 5 http://10.0.3.2/)"; for s in 1372 1373 1472; do nsx client ping -c2 -W1 -M do -s $s 10.0.3.2; done; nsx r2 iptables -nvL OUTPUT; capture server s0 8 'tcp port 80 or icmp'; }
fix() { icmp -D; }
cleanup() { drop_topology; }
