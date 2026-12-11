# Volumes lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Each key becomes a file. Spring Boot reads an application.yaml from /config, and db.password from /etc/secrets/db/password
printf 'hello:\n  message: Hello from a ConfigMap volume\n' > /tmp/application.yaml
oc create configmap hello-config --from-file=/tmp/application.yaml
oc create secret generic hello-db \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v1

oc set volume deploy/hello-microservice --add --type=configmap --configmap-name=hello-config \
    --mount-path=/config
oc set volume deploy/hello-microservice --add --type=secret --secret-name=hello-db \
    --mount-path=/etc/secrets/db
oc set env deploy/hello-microservice SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/config/
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -- ls /config /etc/secrets/db
oc exec deploy/hello-microservice -- curl -s localhost:8080/config | jq -c '{message}'
oc exec deploy/hello-microservice -- curl -s localhost:8080/secret | jq -c .
