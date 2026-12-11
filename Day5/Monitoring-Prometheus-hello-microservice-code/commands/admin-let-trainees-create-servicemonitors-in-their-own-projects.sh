# Monitoring with Prometheus lab
# Commands for ADMIN: Let trainees create ServiceMonitors in their own projects, copied from the lab handout.
# Paste them one block at a time.

# Creating a ServiceMonitor needs the monitoring-edit role. Viewing PrometheusRules needs monitoring-rules-view. OpenShift binds them per project, but each trainee's project jegan is created and deleted in every lab. So add the same rights to the admin role, which every project creator gets
oc apply -f admin/monitoring-for-project-admins.yaml
oc get clusterrole monitoring-edit monitoring-rules-view
oc get clusterrole admin -o yaml | grep -B2 -A6 servicemonitors
