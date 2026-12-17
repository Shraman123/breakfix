# breakfix

A cloud support practice lab. It breaks real systems in 13 ways, proves the customer would notice, diagnoses each fault with a read-only tool that isn't told what was broken, applies the fix, and proves service is back. Everything runs on a real Ubuntu VM in GitHub Actions: kernel network namespaces, FRR routers, strongSwan, HAProxy, nginx, systemd and a Kubernetes (kind) cluster. Nothing is mocked.

| Domain | Scenario | What the customer sees | Root cause |
|---|---|---|---|
| Compute | `compute-inodes` | "No space left on device", but the disk looks almost empty | Expired session files used every inode |
| Compute | `compute-deleted-log` | Disk full, and deleting the log freed nothing | A process still holds the deleted file open |
| Compute | `compute-fd-leak` | Service is "active" but returns empty replies | New release leaks file descriptors up to `LimitNOFILE` |
| Network | `network-ospf-mtu` | A whole subnet is unreachable | MTU mismatch: OSPF stuck in ExStart/Exchange |
| Network | `network-bgp-as` | Site unreachable after a peering change | Wrong `remote-as`: "Bad Peer AS" |
| Network | `network-pmtu-blackhole` | Small pages load, downloads hang | Smaller tunnel MTU, and ICMP "fragmentation needed" is dropped |
| Network | `network-lb-health` | 503 from the load balancer; servers are fine | Health check path changed in the new release |
| PaaS | `paas-service-selector` | Service unreachable, pods Running | Service selector matches no pods |
| PaaS | `paas-oom-killed` | Pod restarts again and again | Cache set larger than the memory limit |
| PaaS | `paas-netpol-dns` | App cannot reach its API by name | NetworkPolicy restricts egress and forgot port 53 |
| Security | `security-tls-chain` | Certificate error in curl after a renewal | Intermediate certificate not installed |
| Security | `security-ipsec-proposal` | Site-to-site VPN down | IKE ciphers differ: `NO_PROPOSAL_CHOSEN` |
| Security | `security-nat-missing` | No internet access from a private subnet | Source NAT rule lost in a firewall change |

Worked tickets, with the customer reply for each: [docs/CASES.md](docs/CASES.md).

## How a scenario passes

`lab/run.sh` fails the scenario unless all of these hold:

1. After setup, the customer check succeeds and triage reports **no** cause.
2. After the fault, the customer check fails three times in a row.
3. Triage names the expected cause, and only that cause.
4. After the fix, the customer check succeeds and triage is quiet again.

Output from a full passing run, including packet captures, is in [docs/evidence](docs/evidence). Every [workflow run](../../actions) uploads its own.

## The triage tool

`triage/` is Python standard library only and changes nothing on the system. It separates causes from symptoms and prints the evidence and the next step.

```
sudo python3 -m triage --url http://10.0.3.2/ --netns client --router r1 --router r2
sudo python3 -m triage --k8s shop
```

## Run it

On a disposable Ubuntu 24.04 VM (it needs root and changes networking); the packages are in [lab.yml](.github/workflows/lab.yml).

```
sudo lab/run.sh network-pmtu-blackhole
sudo lab/run.sh all
python3 -m unittest discover -s tests
```

## Limits

- The same person wrote the faults and the checks. A 13/13 result shows the tool covers these faults, not that it would diagnose unseen ones.
- Each scenario has one fault. Real incidents often have several.
- Routers are FRR on Linux, not Cisco or Juniper hardware, and Kubernetes is a single-node kind cluster.

Built with AI assistance (Claude Code).
