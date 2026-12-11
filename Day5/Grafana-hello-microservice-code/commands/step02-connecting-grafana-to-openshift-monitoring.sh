# Grafana lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time.

oc create sa grafana-reader
oc policy add-role-to-user view -z grafana-reader
oc apply -f openshift/grafana-reader-token.yaml
until oc get secret grafana-reader-token -o jsonpath='{.data.token}' | grep -q .; do
    sleep 2; done

cat openshift/hello-datasource.yaml
sed "s/PROJECT/$(oc project -q)/" openshift/hello-datasource.yaml | oc apply -f -
sleep 10
oc get grafanadatasource
curl -sk -u "admin:$PASS" "$GRAFANA/api/datasources/uid/openshift-monitoring/health"

DS=$GRAFANA/api/datasources/proxy/uid/openshift-monitoring/api/v1/query
curl -sk -u "admin:$PASS" -G "$DS" -d namespace=jegan \
    --data-urlencode 'query=sum by (lang) (hello_greetings_total)' \
    | jq -c '.data.result[] | [.metric.lang, .value[1]]'
curl -sk -u "admin:$PASS" -G "$DS" -d namespace=openshift-monitoring \
    --data-urlencode 'query=up' -o /dev/null -w '%{http_code}\n'
