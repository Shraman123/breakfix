source lab/k8s-app.sh; EXPECT=service-selector-mismatch
break_it() { app 5 api-v2 | kubectl apply -f -; }        # Service edited for a release that never shipped
evidence() { kubectl -n shop get deploy,pods --show-labels; kubectl -n shop get svc api -o wide; kubectl -n shop get endpointslices; }
fix() { app 5 | kubectl apply -f -; }
