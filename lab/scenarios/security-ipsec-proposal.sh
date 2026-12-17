EXPECT=ipsec-proposal-mismatch; TRIAGE=(--vpn gw-a --vpn gw-b)
conf() { # name left right leftnet rightnet ike
  mkdir -p /tmp/vpn/$1; echo ': PSK "lab-only-key"' > /tmp/vpn/$1/ipsec.secrets
  cat > /tmp/vpn/$1/ipsec.conf <<C
conn site
  keyexchange=ikev2
  authby=secret
  left=$2
  leftsubnet=$4
  right=$3
  rightsubnet=$5
  ike=$6!
  esp=aes256-sha256!
  auto=start
  keyingtries=%forever
  dpdaction=restart
  closeaction=restart
C
}
GOOD=aes256-sha256-modp2048; OLD=aes128-sha1-modp1024
gw() { docker run -d --name $1 --network vpn --ip $2 --cap-add NET_ADMIN -v /tmp/vpn/$1/ipsec.conf:/etc/ipsec.conf:ro -v /tmp/vpn/$1/ipsec.secrets:/etc/ipsec.secrets:ro lab-ipsec \
  sh -c "rm -f /var/run/*charon.pid; ip addr add $3/32 dev lo; exec ipsec start --nofork"; }
setup() { docker build -q -t lab-ipsec "$ROOT/lab/ipsec"; docker network create --subnet 172.30.0.0/24 vpn
  conf gw-a 172.30.0.2 172.30.0.3 10.1.0.1/32 10.2.0.1/32 $GOOD; conf gw-b 172.30.0.3 172.30.0.2 10.2.0.1/32 10.1.0.1/32 $GOOD
  gw gw-a 172.30.0.2 10.1.0.1; gw gw-b 172.30.0.3 10.2.0.1; }
ike_b() { sed -i "s/ike=.*/ike=$1!/" /tmp/vpn/gw-b/ipsec.conf; docker restart -t 2 gw-b gw-a; sleep 6; }
break_it() { ike_b $OLD; }                # far end "upgraded" from an old template
check() { docker exec gw-a ping -c1 -W2 -I 10.1.0.1 10.2.0.1; }
evidence() { docker exec gw-a ipsec statusall | tail -5; for g in gw-a gw-b; do echo "## $g"; docker ps -a --filter name=$g --format "{{.Status}}"; docker logs --tail 40 $g 2>&1 | grep -iE 'proposal|NO_PROP|retransmit|error' | tail -8; done; }
fix() { ike_b $GOOD; }
cleanup() { docker rm -f gw-a gw-b; docker network rm vpn; rm -rf /tmp/vpn; }
