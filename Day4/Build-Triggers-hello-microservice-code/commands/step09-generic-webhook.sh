# Build Triggers lab
# Commands for Step 9, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Plain call, no body. This works without a token because of the RoleBinding from Step 7. A CI job that has a service account token can add -H "Authorization: Bearer $TOKEN", which also works on clusters without that RoleBinding.
curl -sk -X POST $GEN_URL | jq -r '.metadata.name'
oc describe build hello-microservice-6 | grep 'Build trigger cause'

# Build the older commit you recorded in Step 1, the way a CI job rolls back to a known good version. Save the body as generic-rollback.json:
cat > generic-rollback.json <<EOF
{
  "git": {
    "uri": "https://github.com/tektutor/spring-ms.git",
    "ref": "master",
    "commit": "$OLD_SHA",
    "author":    { "name": "CI Bot", "email": "ci@example.com" },
    "committer": { "name": "CI Bot", "email": "ci@example.com" },
    "message": "Roll back to the previous commit"
  },
  "env": [
    { "name": "BUILD_REASON", "value": "rollback" }
  ]
}
EOF
curl -sk -X POST -H 'Content-Type: application/json' \
    --data-binary @generic-rollback.json $GEN_URL | jq -r '.metadata.name'

# Check the commit and the variable that the webhook passed in:
oc describe build hello-microservice-7 | grep -E 'Build trigger cause|Commit'
oc get build hello-microservice-7 -o jsonpath='{.spec.strategy.sourceStrategy.env}' | jq
