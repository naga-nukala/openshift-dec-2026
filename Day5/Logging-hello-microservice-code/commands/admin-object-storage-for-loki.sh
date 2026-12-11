# Logging lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc get storageclass
oc apply -f admin/minio.yaml
oc -n minio rollout status deploy/minio --timeout=300s
oc -n minio wait --for=condition=Complete job/create-bucket --timeout=300s
oc -n minio logs job/create-bucket

oc -n openshift-logging create secret generic logging-loki-s3 \
    --from-literal=bucketnames=loki \
    --from-literal=endpoint=http://minio.minio.svc:9000 \
    --from-literal=access_key_id=loki \
    --from-literal=access_key_secret=classroom-loki-2026 \
    --from-literal=region=us-east-1
