# Deployment Strategies lab
# Commands for Step 8, copied from the lab handout.
# Paste them one block at a time.

# Argo Rollouts replaces a Deployment with a Rollout that runs the canary steps for you: set a weight, pause, check, go on. It needs the ADMIN setup. Check that you can use it
oc api-resources --api-group=argoproj.io | grep -w Rollout
oc auth can-i create rollouts.argoproj.io
oc argo rollouts version

# Create the Rollout with v1 (steps: 25%, pause until promoted, 50%, pause 30s, 100%), a Service and a Route for it
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code
oc apply -f openshift/hello-rollout.yaml
oc create service clusterip hello-rollout --tcp=8080:8080
oc expose svc/hello-rollout
oc argo rollouts status hello-rollout --timeout=3m

# Release v2. The Rollout stops at step 1 (25%) and waits
oc argo rollouts set image hello-rollout hello-microservice=hello-microservice:v2
sleep 40
oc argo rollouts get rollout hello-rollout
for i in $(seq 40); do curl -s http://hello-rollout-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c

# Promote: the Rollout goes on to 50%, waits 30 seconds by itself, then 100%
oc argo rollouts promote hello-rollout
oc argo rollouts status hello-rollout --timeout=3m
oc argo rollouts get rollout hello-rollout | head -12
