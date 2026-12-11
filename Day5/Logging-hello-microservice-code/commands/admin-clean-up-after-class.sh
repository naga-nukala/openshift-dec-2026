# Logging lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc -n elk rollout restart deploy/elasticsearch
oc delete -f admin/elk.yaml
oc delete -f admin/logging-uiplugin.yaml -f admin/logging-for-trainees.yaml
oc delete -f admin/clusterlogforwarder.yaml
oc -n openshift-logging delete lokistack logging-loki
oc -n openshift-logging delete pvc --all
oc -n openshift-logging delete secret logging-loki-s3
oc delete -f admin/minio.yaml
