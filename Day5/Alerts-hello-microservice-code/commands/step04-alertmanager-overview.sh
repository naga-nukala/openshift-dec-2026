# Alerts lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time.

cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code
cat openshift/hello-alertmanagerconfig.yaml
sed "s/PROJECT/$(oc project -q)/" openshift/hello-alertmanagerconfig.yaml | oc apply -f -
oc get alertmanagerconfig

sleep 90
oc logs deploy/alert-sink | grep ALERT
oc exec deploy/hello-microservice -- curl -sk -G "$AM/alerts" -H "$AUTH" -d namespace=jegan \
    | jq -c '.[] | [.labels.alertname, .status.state, .receivers[].name]'

kill %1
sleep 180
oc logs deploy/alert-sink | grep ALERT

oc scale deploy/hello-microservice --replicas=0
sleep 150
oc logs deploy/alert-sink | grep 'ALERT.*HelloMicroserviceDown'
oc scale deploy/hello-microservice --replicas=1
oc rollout status deploy/hello-microservice
sleep 90
oc logs deploy/alert-sink | grep 'ALERT.*HelloMicroserviceDown'
