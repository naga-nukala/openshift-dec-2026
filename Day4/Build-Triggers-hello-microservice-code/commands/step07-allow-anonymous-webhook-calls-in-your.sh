# Build Triggers lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# See the problem. Send the ping event that GitHub sends when you add a webhook:
curl -sk -o /dev/null -w '%{http_code}\n' -X POST \
    -H 'X-GitHub-Event: ping' -H 'Content-Type: application/json' -d '{}' $GH_URL

# Step 7: Allow anonymous webhook calls in your project
oc apply -f webhook-access.yaml
