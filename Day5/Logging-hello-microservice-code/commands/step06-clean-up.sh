# Logging lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time.

kill %1 2>/dev/null
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
