# Monitoring with Prometheus lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time.

# Prometheus finds targets through a ServiceMonitor: it selects Services by label, and scrapes every pod behind them on a named port. The Service from oc new-app has no port 8081, so add one
cd ~/openshift-dec-2026/Day5/Monitoring-Prometheus-hello-microservice-code
cat openshift/hello-metrics-service.yaml openshift/hello-servicemonitor.yaml
oc apply -f openshift/hello-metrics-service.yaml
oc apply -f openshift/hello-servicemonitor.yaml
oc get servicemonitor
oc get endpointslices -l kubernetes.io/service-name=hello-metrics

# Wait one minute for the first scrapes, then ask for up again, and look at the labels of one series
sleep 60
Q='up'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" \
    | jq -c '.data.result[] | [.metric.job, .metric.pod, .value[1]]'
oc exec deploy/hello-microservice -- curl -sk -G "$THANOS" -H "Authorization: Bearer $TOKEN" \
    --data-urlencode namespace=jegan --data-urlencode "query=$Q" | jq '.data.result[0].metric'
