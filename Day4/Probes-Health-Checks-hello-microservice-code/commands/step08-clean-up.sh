# Probes and Health Checks lab
# Commands for Step 8, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Step 8: Clean up
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
