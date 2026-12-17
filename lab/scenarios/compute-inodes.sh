EXPECT=inode-exhaustion; M=/mnt/lab-inodes; TRIAGE=(--mount $M)
setup() { mkdir -p $M; truncate -s 64M /tmp/inodes.img; mkfs.ext4 -qF -N 2048 /tmp/inodes.img; mount -o loop /tmp/inodes.img $M; mkdir $M/sessions; }
break_it() { (cd $M/sessions && seq -f 'sess_%g' 3000 | xargs touch) ; true; }   # session files never expired
check() { local f=$M/upload.$$; echo data > $f && rm $f; }
evidence() { df -h $M; df -i $M; for d in $M/*/; do echo "$(find "$d" | wc -l) files in $d"; done; }
fix() { find $M/sessions -name 'sess_*' -delete; }
cleanup() { umount $M; rm -f /tmp/inodes.img; }
