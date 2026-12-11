# Deployment Strategies lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time.

# The default strategy. New pods start one by one, old pods stop once the new ones are Ready. Deploy v1 with 4 pods, a readiness probe, maxSurge 1 and maxUnavailable 0, and expose it
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code
oc apply -f openshift/hello-deployment.yaml
oc rollout status deploy/hello
oc expose deploy/hello --port=8080
oc expose svc/hello
oc get route hello
oc get deploy hello -o jsonpath='{.spec.strategy}{"\n"}'
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version

# Start a loop in the background: 150 requests, one every half second, saved to rolling.log. Then roll out v2 while it runs
for i in $(seq 150); do curl -sf -m 2 http://hello-jegan.apps.ocp4.palmeto.org/version \
    || echo failed; sleep 0.5; done > rolling.log &
oc set image deploy/hello hello-microservice=hello-microservice:v2
oc annotate deploy/hello kubernetes.io/change-cause="v2 rolling update"
oc rollout status deploy/hello
wait
cut -d' ' -f1 rolling.log | uniq -c
grep -c failed rolling.log
