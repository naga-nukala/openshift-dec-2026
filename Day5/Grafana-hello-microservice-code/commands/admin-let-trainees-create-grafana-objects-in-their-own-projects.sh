# Grafana lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc apply -f admin/grafana-for-project-admins.yaml
oc get clusterrole admin -o yaml | grep -B2 -A6 'grafana.integreatly.org$'
