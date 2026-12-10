# Probes and Health Checks lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# A health group picks which checks count. Readiness includes the fake dependency "downstream", liveness does not
grep -A7 '      group:' ~/spring-ms/src/main/resources/application.yaml

# Take the dependency down: readiness goes DOWN, liveness stays UP
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/downstream/down; echo
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/health/readiness \
    | jq -c '{status, downstream: .components.downstream.status}'
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/health/liveness \
    | jq -c '{status}'
sleep 15
oc get pods -l deployment=hello-microservice
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/downstream/up; echo
