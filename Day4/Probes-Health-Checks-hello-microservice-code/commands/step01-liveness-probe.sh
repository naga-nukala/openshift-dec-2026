# Probes and Health Checks lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Liveness answers "is the app still alive?". If it fails 3 times, the kubelet restarts the container
oc set probe deploy/hello-microservice --liveness \
    --get-url=http://:8081/actuator/health/liveness \
    --initial-delay-seconds=30 --period-seconds=5 --failure-threshold=3
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- curl -s -X POST localhost:8080/probe/liveness/break; echo
sleep 30
oc get pods -l deployment=hello-microservice
