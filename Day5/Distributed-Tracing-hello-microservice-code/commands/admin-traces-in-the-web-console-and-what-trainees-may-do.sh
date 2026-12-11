# Distributed Tracing lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc apply -f admin/tracing-uiplugin.yaml
oc apply -f admin/tracing-for-trainees.yaml
sleep 30
oc get uiplugin distributed-tracing
oc get clusterrole admin -o yaml | grep -B2 -A3 'opentelemetrycollectors$'
