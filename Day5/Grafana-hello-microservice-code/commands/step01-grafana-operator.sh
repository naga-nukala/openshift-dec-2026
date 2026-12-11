# Grafana lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time.

oc auth can-i create grafanas.grafana.integreatly.org
cd ~/openshift-dec-2026/Day5/Grafana-hello-microservice-code
cat openshift/hello-grafana.yaml
oc apply -f openshift/hello-grafana.yaml
S='{.status.stage}/{.status.stageStatus}'
until [ "$(oc get grafana hello-grafana -o jsonpath="$S")" = complete/success ]; do
    sleep 5; done
oc rollout status deploy/hello-grafana-deployment
oc get grafana
oc get deploy,svc,route,secret -l app.kubernetes.io/managed-by=grafana-operator

GRAFANA=https://$(oc get route hello-grafana-route -o jsonpath='{.spec.host}')
PASS=$(oc get secret hello-grafana-admin-credentials \
    -o jsonpath='{.data.GF_SECURITY_ADMIN_PASSWORD}' | base64 -d)
echo $GRAFANA admin $PASS
curl -sk "$GRAFANA/api/health"
