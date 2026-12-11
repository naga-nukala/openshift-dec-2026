# Logging lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time.

oc get pods -l deployment=hello-microservice
oc logs deploy/hello-microservice --tail=3
POD=$(oc get pods -l deployment=hello-microservice -o jsonpath='{.items[0].metadata.name}')
echo $POD
oc delete pod $POD
oc logs $POD

oc -n openshift-logging get clusterlogforwarder,lokistack
oc -n openshift-logging get ds collector
oc -n openshift-logging get clusterlogforwarder collector \
    -o jsonpath='{range .spec.pipelines[*]}{.name}: {.inputRefs} -> {.outputRefs}{"\n"}{end}'
oc auth can-i get application.loki.grafana.com/logs -n jegan
oc auth can-i get application.loki.grafana.com/logs -n default
