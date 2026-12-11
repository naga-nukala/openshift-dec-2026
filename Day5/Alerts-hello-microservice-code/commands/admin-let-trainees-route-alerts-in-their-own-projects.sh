# Alerts lab
# Commands for ADMIN: Let trainees route alerts in their own projects, copied from the lab handout.
# Paste them one block at a time.

oc apply -f admin/alert-routing-for-project-admins.yaml
oc get clusterrole alert-routing-edit
oc get clusterrole admin -o yaml | grep -B3 -A3 alertmanagerconfigs
