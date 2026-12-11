# Deployment Strategies lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time.

# Run both versions at full size, each with its own Service. The Route sends all traffic to one of them. Blue = v1, green = v2
oc create deployment hello-blue --image=hello-microservice:v1 --replicas=2 --port=8080
oc create deployment hello-green --image=hello-microservice:v2 --replicas=2 --port=8080
oc set probe deploy/hello-blue deploy/hello-green --readiness --get-url=http://:8080/readyz
oc expose deploy/hello-blue --port=8080
oc expose deploy/hello-green --port=8080
oc rollout status deploy/hello-blue
oc rollout status deploy/hello-green
oc expose svc/hello-blue --name=hello
oc get route hello
for i in $(seq 10); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c

# Test green inside the cluster before any user sees it. Then switch the Route to green, and back
oc exec deploy/hello-blue -- curl -s hello-green:8080/version
oc patch route hello --type=merge -p '{"spec":{"to":{"name":"hello-green"}}}'
sleep 5
for i in $(seq 10); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
oc patch route hello --type=merge -p '{"spec":{"to":{"name":"hello-blue"}}}'
sleep 5
for i in $(seq 10); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
