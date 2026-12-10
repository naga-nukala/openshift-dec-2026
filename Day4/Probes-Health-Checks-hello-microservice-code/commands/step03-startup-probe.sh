# Probes and Health Checks lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Add it first (up to 10 x 12 = 120 seconds), then make the app take 60 seconds to start
oc set probe deploy/hello-microservice --liveness --initial-delay-seconds=0
oc set probe deploy/hello-microservice --startup \
    --get-url=http://:8081/actuator/health/liveness --period-seconds=10 --failure-threshold=12
oc set env deploy/hello-microservice HELLO_STARTUP_DELAY=60s
oc rollout status deploy/hello-microservice --timeout=5m
oc get pods -l deployment=hello-microservice

# Remove the delay, keep the startup probe
oc set env deploy/hello-microservice HELLO_STARTUP_DELAY-
oc rollout status deploy/hello-microservice
