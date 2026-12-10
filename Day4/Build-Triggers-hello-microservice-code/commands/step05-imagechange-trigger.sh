# Build Triggers lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Add the trigger:
oc patch bc/hello-microservice --type=json -p '[
    {"op":"add","path":"/spec/triggers/-","value":{"type":"ImageChange","imageChange":{}}}]'
oc get bc hello-microservice -o jsonpath='{.spec.triggers}' | jq

# Watch the builds. The trigger has never recorded a builder image, so it treats the current one as new and usually starts build 2 within a few seconds:
oc get builds -w

# Simulate a new builder release. List the published tags and pick an older version, for example 1.20:
skopeo list-tags docker://registry.access.redhat.com/ubi9/openjdk-21 | jq -r '.Tags[]' | grep -E '^1\.[0-9]+$'
oc tag --source=docker registry.access.redhat.com/ubi9/openjdk-21:1.20 openjdk-21:latest
oc get builds -w

# When build 3 starts, look at why it ran and which builder digest it used:
oc describe build hello-microservice-3 | grep -E 'Build trigger cause|Image ID'
oc get bc hello-microservice -o jsonpath='{.status.imageChangeTriggers}' | jq

# Move the tag back to the current release and turn on scheduled import. OpenShift then checks the Red Hat registry about every 15 minutes, and a new release rebuilds your app with nobody watching:
oc import-image openjdk-21:latest \
    --from=registry.access.redhat.com/ubi9/openjdk-21:latest --confirm --scheduled
