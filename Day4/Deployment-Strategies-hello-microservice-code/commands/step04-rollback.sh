# Deployment Strategies lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time.

# Undo goes back to the previous revision. --to-revision picks any revision from the history
oc rollout undo deploy/hello
oc rollout status deploy/hello
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version
oc rollout undo deploy/hello --to-revision=2
oc rollout status deploy/hello
curl -s http://hello-jegan.apps.ocp4.palmeto.org/version
oc rollout history deploy/hello

# Remove hello before the next step
oc delete deployment/hello service/hello route/hello
