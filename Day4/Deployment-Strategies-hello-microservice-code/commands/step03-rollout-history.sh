# Deployment Strategies lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time.

# Every change to the pod template makes a new ReplicaSet and a new revision. Ship a bad release: tag v3 does not exist
oc set image deploy/hello hello-microservice=hello-microservice:v3
oc annotate deploy/hello kubernetes.io/change-cause="v3 bad release"
oc rollout status deploy/hello --timeout=60s
oc get pods -l app=hello
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version

# Read the history and one revision
oc rollout history deploy/hello
oc rollout history deploy/hello --revision=2 | grep Image
oc get rs -l app=hello
