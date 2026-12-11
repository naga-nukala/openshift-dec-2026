# Volumes lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# The claim is ReadWriteOnce (RWO): one node at a time. Ask for a second pod and see where it runs
oc get pvc hello-data -o jsonpath='{.status.accessModes}{"\n"}'
oc scale deploy/hello-microservice --replicas=2
sleep 60
oc get pods -l deployment=hello-microservice -o wide
oc get events --field-selector reason=FailedAttachVolume -o custom-columns=MESSAGE:.message
oc scale deploy/hello-microservice --replicas=1
