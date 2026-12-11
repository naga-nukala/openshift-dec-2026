# Volumes lab
# Commands for Step 11, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Deleting the project deletes its PVCs. With reclaim policy Delete, the PVs and their data go too
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
