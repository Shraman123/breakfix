EXPECT=deleted-open-file; M=/mnt/lab-logs; TRIAGE=(--mount $M)
setup() { mkdir -p $M; truncate -s 64M /tmp/logs.img; mkfs.ext4 -qF -m 0 /tmp/logs.img; mount -o loop /tmp/logs.img $M; }
break_it() { # app fills its log; a cron job then deletes the file instead of rotating it
  python3 -c "
import time
f = open('$M/app.log', 'wb', buffering=0)
try:
    while True: f.write(b'x' * 2**20)
except OSError: pass
time.sleep(600)" & echo $! > /tmp/app.pid; sleep 3; rm $M/app.log; }
check() { dd if=/dev/zero of=$M/probe bs=1M count=10 status=none; local r=$?; rm -f $M/probe; return $r; }
evidence() { df -h $M; echo "du sees: $(du -sh $M)"; lsof +L1 | grep -E "COMMAND|$M"; }
fix() { kill "$(cat /tmp/app.pid)"; sleep 1; }
cleanup() { kill "$(cat /tmp/app.pid)"; umount $M; rm -f /tmp/logs.img; }
