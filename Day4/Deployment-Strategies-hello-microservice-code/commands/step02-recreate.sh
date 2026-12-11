# Deployment Strategies lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time.

# Recreate stops all old pods first, then starts the new ones. Switch to Recreate and go back to v1
oc patch deploy/hello --type=merge \
    -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
for i in $(seq 100); do curl -sf -m 2 http://hello-jegan.apps.ocp4.palmeto.org/version \
    || echo failed; sleep 0.5; done > recreate.log &
oc set image deploy/hello hello-microservice=hello-microservice:v1
oc annotate deploy/hello kubernetes.io/change-cause="v1 again with Recreate"
oc rollout status deploy/hello
wait
cut -d' ' -f1 recreate.log | uniq -c

# Go back to the rolling strategy for the next steps
oc patch deploy/hello --type=merge -p '{"spec":{"strategy":{"type":"RollingUpdate",
    "rollingUpdate":{"maxSurge":1,"maxUnavailable":0}}}}'
