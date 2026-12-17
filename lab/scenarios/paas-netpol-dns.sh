source lab/k8s-app.sh; EXPECT=netpol-blocks-dns
policy() { cat <<Y
apiVersion: networking.k8s.io/v1
kind: NetworkPolicy
metadata: {name: web-egress, namespace: shop}
spec:
  podSelector: {matchLabels: {app: web}}
  policyTypes: [Egress]
  egress:
  - {to: [{podSelector: {matchLabels: {app: api}}}], ports: [{port: 8000}]}
$1
Y
}
break_it() { policy "" | kubectl apply -f -; }           # least-privilege policy that forgot DNS
evidence() { ip=$(kubectl -n shop get pod -l app=api -o jsonpath='{.items[0].status.podIP}'); kubectl -n shop exec web -- wget -q -T 4 -O /dev/null http://$ip:8000/ && echo "by pod IP: works"; kubectl -n shop exec web -- nslookup api.shop.svc.cluster.local; kubectl -n shop describe netpol web-egress; }
fix() { policy "  - {ports: [{port: 53, protocol: UDP}, {port: 53, protocol: TCP}]}" | kubectl apply -f -; }
