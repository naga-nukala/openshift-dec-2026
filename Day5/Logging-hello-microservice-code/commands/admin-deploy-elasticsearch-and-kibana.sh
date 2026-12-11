# Logging lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc apply -f admin/elk.yaml
oc -n elk rollout status deploy/elasticsearch --timeout=300s
oc -n elk rollout status deploy/kibana --timeout=300s
oc -n elk exec deploy/elasticsearch -- curl -s localhost:9200
oc -n elk get route kibana
