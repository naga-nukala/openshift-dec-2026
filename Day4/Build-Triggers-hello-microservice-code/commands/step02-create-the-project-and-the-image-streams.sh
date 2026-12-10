# Build Triggers lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Log in and create the project:
oc login -u jegan https://api.cluster.example.com:6443
oc new-project jegan

# Apply it and wait until the builder tag has an image:
oc apply -f triggers-imagestreams.yaml
oc get istag openjdk-21:latest
