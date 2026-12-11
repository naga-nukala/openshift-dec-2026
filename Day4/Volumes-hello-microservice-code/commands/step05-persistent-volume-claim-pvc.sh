# Volumes lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Recreate stops the old pod before the new one starts, because only one node can attach this disk at a time
oc patch deploy/hello-microservice \
    -p '{"spec":{"strategy":{"type":"Recreate","rollingUpdate":null}}}'
oc set volume deploy/hello-microservice --add --name=data --type=pvc --claim-name=hello-data \
    --claim-size=1Gi --claim-mode=ReadWriteOnce --mount-path=/data
oc rollout status deploy/hello-microservice
oc get pvc hello-data

# Write a file, delete the pod: the file is still there
oc exec deploy/hello-microservice -- sh -c 'date > /data/hello.txt'
oc delete pod -l deployment=hello-microservice --wait
oc wait --for=condition=Ready pod -l deployment=hello-microservice --timeout=180s
oc exec deploy/hello-microservice -- cat /data/hello.txt
