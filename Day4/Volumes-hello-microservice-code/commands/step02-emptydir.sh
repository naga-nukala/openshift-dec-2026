# Volumes lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Add an empty scratch directory, write a file, delete the pod
oc set volume deploy/hello-microservice --add --name=scratch --type=emptyDir --mount-path=/scratch
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- sh -c 'date > /scratch/hello.txt'
oc exec deploy/hello-microservice -- cat /scratch/hello.txt
oc delete pod -l deployment=hello-microservice --wait
oc wait --for=condition=Ready pod -l deployment=hello-microservice --timeout=120s
oc exec deploy/hello-microservice -- cat /scratch/hello.txt
