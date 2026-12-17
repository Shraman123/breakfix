source lab/k8s-app.sh; EXPECT=oom-killed
break_it() { app 200 | kubectl apply -f -; sleep 15; }   # cache size raised past the 64Mi limit
evidence() { kubectl -n shop get pods; kubectl -n shop describe pod -l app=api | grep -A8 -E 'Last State|Limits'; kubectl -n shop get events --sort-by=.lastTimestamp | tail -6; }
fix() { app 5 | kubectl apply -f -; }
