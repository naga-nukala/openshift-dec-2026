# Logging lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc apply -f admin/logging-uiplugin.yaml
oc apply -f admin/logging-for-trainees.yaml
sleep 30
oc get uiplugin logging
oc get clusterrole admin -o yaml | grep -B2 -A6 'loki.grafana.com$'
