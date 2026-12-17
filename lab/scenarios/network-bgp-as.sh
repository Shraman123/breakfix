EXPECT=bgp-wrong-as; TRIAGE=(--url http://10.0.3.2/ --netns client --router r1 --router r2)
conf() { echo "router bgp $1
 bgp router-id $2
 no bgp ebgp-requires-policy
 neighbor $3 remote-as $4
 neighbor $3 timers 1 3
 neighbor $3 timers connect 2
 address-family ipv4 unicast
  network $5"; }
setup() { topology; serve server 80; frr r1 "$(conf 65001 1.1.1.1 10.0.2.2 65002 10.0.1.0/24)" bgpd; frr r2 "$(conf 65002 2.2.2.2 10.0.2.1 65001 10.0.3.0/24)" bgpd; }
peer_as() { vtysh -N r2 -c 'conf t' -c 'router bgp 65002' -c "neighbor 10.0.2.1 remote-as $1"; }
break_it() { peer_as 65011; sleep 10; }
check() { nsx client curl -sS -m 3 http://10.0.3.2/; }
evidence() { for r in r1 r2; do echo "## $r"; vtysh -N $r -c 'show bgp summary'; nsx $r ip route; done; vtysh -N r2 -c 'show bgp neighbors 10.0.2.1' | grep -iE 'remote AS|state|reset|notification'; capture r1 r1-wan 8 'tcp port 179'; }
fix() { peer_as 65001; }
cleanup() { drop_topology; }
