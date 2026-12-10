# Probes and Health Checks lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# A probe can call a URL (HTTP), open a port (TCP) or run a command in the container (exec). Make startup TCP and readiness exec
oc set probe deploy/hello-microservice --startup --open-tcp=8080 \
    --period-seconds=10 --failure-threshold=12
oc set probe deploy/hello-microservice --readiness --period-seconds=5 --failure-threshold=2 \
    -- curl -sf localhost:8081/actuator/health/readiness
oc rollout status deploy/hello-microservice
oc get deploy hello-microservice -o json | jq -c '.spec.template.spec.containers[0]
    | {startup: .startupProbe.tcpSocket, readiness: .readinessProbe.exec.command,
       liveness: .livenessProbe.httpGet.path}'
