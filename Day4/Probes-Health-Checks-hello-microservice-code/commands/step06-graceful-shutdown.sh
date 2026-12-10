# Probes and Health Checks lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Start a 10-second request, delete the pod 2 seconds later, and watch the request still finish
POD=$(oc get pods -l deployment=hello-microservice -o name)
oc exec $POD -- curl -s "localhost:8080/slow?seconds=10" &
sleep 2
oc delete $POD --wait=false
wait
oc get pods -l deployment=hello-microservice
