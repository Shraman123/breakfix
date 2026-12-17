N=shop; TRIAGE=(--k8s shop)
app() { # name labelvalue cache_mb
cat <<Y
apiVersion: apps/v1
kind: Deployment
metadata: {name: api, namespace: shop}
spec:
  replicas: 1
  strategy: {type: Recreate}
  selector: {matchLabels: {app: api}}
  template:
    metadata: {labels: {app: api}}
    spec:
      terminationGracePeriodSeconds: 1
      containers:
      - name: api
        image: python:3.12-alpine
        imagePullPolicy: IfNotPresent
        command: [python, -c, "import http.server as h; cache = b\"x\" * ($1 * 2**20); h.ThreadingHTTPServer((\"\", 8000), h.SimpleHTTPRequestHandler).serve_forever()"]
        resources: {limits: {memory: 64Mi}}
        readinessProbe: {httpGet: {path: /, port: 8000}, periodSeconds: 2}
---
apiVersion: v1
kind: Service
metadata: {name: api, namespace: shop}
spec: {selector: {app: ${2:-api}}, ports: [{port: 80, targetPort: 8000}]}
---
apiVersion: v1
kind: Pod
metadata: {name: web, namespace: shop, labels: {app: web}}
spec:
  terminationGracePeriodSeconds: 1
  containers: [{name: web, image: "python:3.12-alpine", imagePullPolicy: IfNotPresent, command: [sleep, "3600"]}]
Y
}
setup() { kubectl create ns shop; app 5 | kubectl apply -f -; kubectl -n shop wait --for=condition=Ready pod --all --timeout=120s; }
check() { kubectl -n shop exec web -- wget -q -T 4 -O /dev/null http://api/; }
cleanup() { kubectl delete ns shop --wait=true; }
