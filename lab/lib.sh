# Shared helpers. Every scenario file defines:
#   EXPECT, TRIAGE (array), setup, break_it, check, fix, cleanup, evidence
nsx() { ip netns exec "$@"; }

add_ns() { for n in "$@"; do ip netns add "$n"; nsx "$n" ip link set lo up; done; }

# link nsA ifA cidrA nsB ifB cidrB
link() {
  ip link add "$2" netns "$1" type veth peer name "$5" netns "$4"
  nsx "$1" ip addr add "$3" dev "$2"; nsx "$4" ip addr add "$6" dev "$5"
  nsx "$1" ip link set "$2" up;       nsx "$4" ip link set "$5" up
}

# client --- r1 === r2 --- server
topology() {
  add_ns client r1 r2 server
  link client c0 10.0.1.2/24 r1 r1-lan 10.0.1.1/24
  link r1 r1-wan 10.0.2.1/30 r2 r2-wan 10.0.2.2/30
  link r2 r2-lan 10.0.3.1/24 server s0 10.0.3.2/24
  nsx client ip route add default via 10.0.1.1
  nsx server ip route add default via 10.0.3.1
  for r in r1 r2; do nsx $r sysctl -qw net.ipv4.ip_forward=1; done
}

serve() { # netns port : serves a 2 MB file plus an index
  mkdir -p /tmp/www; head -c 2000000 /dev/zero > /tmp/www/big.bin; echo ok > /tmp/www/index.html
  nsx "$1" python3 -m http.server "$2" --directory /tmp/www >/dev/null 2>&1 &
  echo $! >> /tmp/lab.pids
}

frr() { # router "config" daemons...
  local r=$1 conf=$2; shift 2
  install -d -o frr -g frr /etc/frr/$r /var/run/frr/$r
  printf 'hostname %s\n%s\n' "$r" "$conf" > /etc/frr/$r/frr.conf
  touch /etc/frr/$r/vtysh.conf; chown frr:frr /etc/frr/$r/*
  for d in zebra "$@"; do
    nsx $r /usr/lib/frr/$d -d -N $r -f /etc/frr/$r/frr.conf -A 127.0.0.1
  done
}

drop_topology() {
  [ -f /tmp/lab.pids ] && xargs -r kill < /tmp/lab.pids 2>/dev/null; rm -f /tmp/lab.pids
  for r in r1 r2; do
    for p in /var/run/frr/$r/*.pid; do [ -f "$p" ] && kill "$(cat "$p")"; done
    rm -rf /etc/frr/$r /var/run/frr/$r
  done
  for n in client r1 r2 server; do ip netns del $n 2>/dev/null; done
  return 0
}

capture() { # netns iface seconds filter : pcap + readable text into $OUT
  nsx "$1" timeout "$3" tcpdump -U -s 128 -ni "$2" -w "$OUT/capture.pcap" "$4" >/dev/null 2>&1 &
  local pid=$!; sleep 1; check >/dev/null 2>&1; wait $pid
  tcpdump -nr "$OUT/capture.pcap" 2>/dev/null | head -25
}
