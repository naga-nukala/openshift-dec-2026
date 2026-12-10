# Probes and Health Checks lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Readiness answers "may this pod get traffic?". If it fails, the pod leaves the Service. Nothing restarts
oc set probe deploy/hello-microservice --readiness \
    --get-url=http://:8081/actuator/health/readiness --period-seconds=5 --failure-threshold=2
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/readiness/off; echo
sleep 15
oc get pods -l deployment=hello-microservice
oc get endpointslice -l kubernetes.io/service-name=hello-microservice -o json \
    | jq -c '[.items[].endpoints[] | {ip: .addresses[0], ready: .conditions.ready}]'

# Turn it back on
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/readiness/on; echo
sleep 15
oc get pods -l deployment=hello-microservice
