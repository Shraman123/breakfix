EXPECT=ospf-mtu-mismatch; TRIAGE=(--url http://10.0.3.2/ --netns client --router r1 --router r2)
conf() { echo "interface $2
 ip ospf hello-interval 1
 ip ospf dead-interval 4
 ip ospf network point-to-point
router ospf
 ospf router-id $1
 network 10.0.0.0/16 area 0"; }
setup() { topology; serve server 80; frr r1 "$(conf 1.1.1.1 r1-wan)" ospfd; frr r2 "$(conf 2.2.2.2 r2-wan)" ospfd; }
mtu() { nsx r2 ip link set r2-wan down; nsx r2 ip link set r2-wan mtu "$1"; sleep 6; nsx r2 ip link set r2-wan up; }
break_it() { mtu 1400; sleep 8; }
check() { nsx client curl -sS -m 3 http://10.0.3.2/; }
evidence() { for r in r1 r2; do echo "## $r"; vtysh -N $r -c 'show ip ospf neighbor'; nsx $r ip -br addr; nsx $r ip -o link | grep wan; nsx $r ip route; done; capture r1 r1-wan 8 'ip proto 89'; }
fix() { mtu 1500; }
cleanup() { drop_topology; }
