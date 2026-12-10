# Probes and Health Checks lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Remove every probe, so the console starts from nothing
oc set probe deploy/hello-microservice --remove --liveness --readiness --startup
oc rollout status deploy/hello-microservice

# Check what the console wrote
oc rollout status deploy/hello-microservice
oc get deploy hello-microservice -o json \
    | jq -c '.spec.template.spec.containers[0].readinessProbe'
