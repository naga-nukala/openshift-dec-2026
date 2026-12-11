# Monitoring with Prometheus lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time.

kill %1 2>/dev/null
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
