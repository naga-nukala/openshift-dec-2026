# Build Triggers lab
# Commands for Step 11, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Step 11: Clean up
oc delete project jegan
rm -f triggers-imagestreams.yaml hello-bc.yaml webhook-access.yaml github-*.json generic-rollback.json
