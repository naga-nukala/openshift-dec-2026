# Volumes lab
# Commands for Step 8, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# A volume is defined once in the pod. A volume mount puts it at a path in one container. List them
oc set volume deploy/hello-microservice

# Two mount options: readOnly, and subPath to mount a single file. ConfigMap and Secret volumes are always read-only
oc exec deploy/hello-microservice -- touch /config/test
oc exec deploy/hello-microservice -- touch /data/test
oc set volume deploy/hello-microservice --add --name=one-file --type=configmap \
    --configmap-name=hello-config --sub-path=application.yaml --mount-path=/opt/app/application.yaml
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- ls -l /opt/app
