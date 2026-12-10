# Build Triggers lab
# Commands for Step 8, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# --- 8a. Simulate a GitHub push event ---
# OpenShift reads the branch from ref and the commit from head_commit. Read the current tip of master from GitHub, write the event body, and send it with the header GitHub uses:
NEW_SHA=$(git ls-remote https://github.com/tektutor/spring-ms.git refs/heads/master | cut -f1)
cat > github-push.json <<EOF
{
  "ref": "refs/heads/master",
  "head_commit": {
    "id": "$NEW_SHA",
    "message": "Push event sent with curl",
    "author":    { "name": "jegan", "email": "jegan@example.com" },
    "committer": { "name": "jegan", "email": "jegan@example.com" }
  }
}
EOF
curl -sk -X POST -H 'X-GitHub-Event: push' -H 'Content-Type: application/json' \
    --data-binary @github-push.json $GH_URL | jq -r '.metadata.name'
oc get builds -w

# --- 8a. Simulate a GitHub push event ---
# After build 5 completes, press Ctrl+C and check the cause and commit:
oc describe build hello-microservice-5 | grep -E 'Build trigger cause|Commit|Message'

# --- 8b. Pushes to other branches are ignored ---
# The trigger builds only the branch in spec.source.git.ref. Send the same payload for a feature branch:
sed 's#refs/heads/master#refs/heads/feature#' github-push.json > github-feature.json
curl -sk -X POST -H 'X-GitHub-Event: push' -H 'Content-Type: application/json' \
    --data-binary @github-feature.json $GH_URL
oc get builds | tail -1
