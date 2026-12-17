# Cases

Each case is written the way a support ticket would be: what was reported, how it was narrowed down, the cause, the fix, what stops it coming back, and the reply to the customer. The customers are fictional; the faults and outputs are from the lab.

## Compute

### 1. "No space left on device" on a disk that is nearly empty (`compute-inodes`)
- **Narrowing down:** `df -h` shows free blocks, so it isn't size. `df -i` shows 100% of inodes used. Counting files per directory points to `sessions/`.
- **Cause:** one tiny file per session, never expired. Every file needs an inode, and ext4 fixes their number when the filesystem is created.
- **Fix:** delete expired sessions. **Prevention:** expire sessions on a timer; alert on inode use as well as disk use.
- **Reply:** "Your volume has space, but it has run out of inodes, the records that track each file. Old session files used them all. We've cleared the expired ones and uploads work again. Please add a cleanup job, or this will return; I can share an example."

### 2. Disk full, and deleting the log freed nothing (`compute-deleted-log`)
- **Narrowing down:** `df` says full and `du` says almost empty. That gap usually means a deleted file is still open. `lsof +L1` names the process.
- **Cause:** a cron job removed the log while the app still had it open. Linux frees the space only when the last descriptor closes.
- **Fix:** restart the process (or have it reopen its log). **Prevention:** use logrotate with a reload step instead of `rm`.
- **Reply:** "The log was deleted while your app was still writing to it, so the space was never released. Restarting the app freed it. Please rotate logs with logrotate rather than deleting them."

### 3. Service is active but doesn't answer properly (`compute-fd-leak`)
- **Narrowing down:** systemd says active and the port is listening, so the process is alive. `/proc/PID/fd` has about as many entries as the limit in `/proc/PID/limits`, and nearly all are the same file.
- **Cause:** the new release opens a file per request and never closes it.
- **Fix:** roll back to the previous release. Raising `LimitNOFILE` only delays the failure. **Prevention:** graph open descriptors per process.
- **Reply:** "The latest release leaks file handles and stops working once it reaches its limit. We've rolled back and service is restored. Your developers will need to close the file opened on each request; details are attached."

## Network

### 4. Whole subnet unreachable (`network-ospf-mtu`)
- **Narrowing down:** the route is missing on r1. The OSPF neighbour exists, so hellos pass, but it is stuck in ExStart/Exchange rather than Full. `ip link` shows MTU 1500 on one end and 1400 on the other.
- **Cause:** OSPF database description packets carry the interface MTU, and a router ignores them if the neighbour's is larger than its own.
- **Fix:** match the MTU. **Prevention:** check both ends in the change plan; alert on neighbours that aren't Full.
- **Reply:** "The two routers disagree on packet size on their shared link, so they stopped exchanging routes. We've set both to 1500 and the subnet is reachable."

### 5. Site unreachable after a peering change (`network-bgp-as`)
- **Narrowing down:** the BGP session isn't Established, but TCP 179 connects, so it isn't a firewall. The last notification is "OPEN Message Error/Bad Peer AS".
- **Cause:** r2 expects AS 65011; the peer is AS 65001.
- **Fix:** correct `remote-as`. **Prevention:** peer-review AS numbers; alert on session state.
- **Reply:** "The peering was configured with the wrong AS number for the other side, so it refused the session. It's corrected and routes are back."

### 6. Small pages load, downloads hang (`network-pmtu-blackhole`)
- **Narrowing down:** connecting works and small replies arrive, so routing and the firewall allow the traffic. `ping -M do` works at 1400 bytes and is lost silently at 1401. The capture on the server shows the same full-size segments being retransmitted.
- **Cause:** the path now has a 1400-byte link. The router should send ICMP "fragmentation needed", but a rule drops it, so the sender never learns to use smaller packets.
- **Fix:** allow ICMP type 3 code 4. Clamping TCP MSS is the workaround if you don't control the firewall. **Prevention:** never block all ICMP.
- **Reply:** "Large packets are being dropped on the new tunnel, and a firewall rule hides the message that would tell your server to send smaller ones. We've allowed that message and downloads complete."

### 7. 503 from the load balancer while the servers are fine (`network-lb-health`)
- **Narrowing down:** both servers answer `/` directly. HAProxy stats show them DOWN with `L7STS/404`: they reply over HTTP, but the health path returns 404.
- **Cause:** the release renamed `/healthz` to `/health`.
- **Fix:** update the check. **Prevention:** treat the health path as part of the deployment contract, and roll out one server at a time.
- **Reply:** "Your servers are healthy, but the load balancer was checking a page that no longer exists after your release. We've pointed it at the new one and traffic is flowing."

## PaaS

### 8. Pods Running, Service unreachable (`paas-service-selector`)
- **Narrowing down:** pods are Ready, so the app is fine. The Service has no endpoints. Its selector is `app=api-v2`; the pods have `app=api`.
- **Fix:** correct the selector. **Prevention:** template both from one value; alert on Services with no endpoints.
- **Reply:** "The Service was looking for pods labelled `api-v2`, and none exist. With the label corrected, it has endpoints and responds."

### 9. Pod keeps restarting (`paas-oom-killed`)
- **Narrowing down:** `kubectl describe pod` shows last state OOMKilled, exit code 137, with a 64Mi limit.
- **Cause:** the cache setting was raised to 200 MB, above the limit, so the kernel kills the process.
- **Fix:** restore the cache size, or raise the limit if the memory is really needed. **Prevention:** change cache size and limit together.
- **Reply:** "The new cache size needs more memory than the pod is allowed, so it is stopped each time it starts. We've restored the old value. If you need the larger cache, raise the memory limit above it."

### 10. App cannot reach its API by name (`paas-netpol-dns`)
- **Narrowing down:** calling the pod IP works and the name fails, so it is DNS and not the API. A new NetworkPolicy limits egress to the API only.
- **Cause:** once a policy restricts egress, everything not listed is blocked, including DNS.
- **Fix:** allow UDP and TCP 53. **Prevention:** put a DNS rule in the policy template.
- **Reply:** "The new network policy blocks DNS, so the app can't look up the API's address. We've added a DNS rule and kept the rest of the policy."

## Security

### 11. Certificate error after a renewal (`security-tls-chain`)
- **Narrowing down:** the certificate is in date and the name matches. `openssl s_client -showcerts` shows one certificate sent and "unable to verify the first certificate".
- **Cause:** only the leaf was installed. Some browsers fetch or cache the missing intermediate, so it can look fine there and fail in curl and API clients.
- **Fix:** install leaf plus intermediate and reload. **Prevention:** test renewals with `openssl s_client`, not only a browser.
- **Reply:** "Your new certificate is valid, but the server isn't sending the intermediate certificate that links it to a trusted root. We've installed the full chain and API clients connect again."

### 12. Site-to-site VPN down (`security-ipsec-proposal`)
- **Narrowing down:** the gateways reach each other, so UDP 500 is open. The log shows `NO_PROPOSAL_CHOSEN`, with different received and configured proposals.
- **Cause:** one side offers AES-256/SHA-256/group 14, the other only AES-128/SHA-1/group 2.
- **Fix:** move the old side up to the stronger set, not the other way round. **Prevention:** agree a written parameter sheet with the other side.
- **Reply:** "The two VPN gateways have no encryption settings in common. Yours was using an older, weaker set. We've matched it to the stronger one and the tunnel is up."

### 13. No internet from a private subnet (`security-nat-missing`)
- **Narrowing down:** the packets do reach the server, but with a private source address. conntrack on the router shows `[UNREPLIED]`, with replies expected at 10.0.1.2. The server can't route back to that.
- **Cause:** the MASQUERADE rule was removed in a firewall change.
- **Fix:** restore it and flush the stale conntrack entries. **Prevention:** keep firewall rules in version control.
- **Reply:** "Traffic was leaving your network with internal addresses, so replies had nowhere to go. The address translation rule had been lost in a change. It's restored and access is back."
