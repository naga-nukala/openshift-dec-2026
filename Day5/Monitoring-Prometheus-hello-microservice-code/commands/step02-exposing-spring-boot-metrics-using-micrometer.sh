# Monitoring with Prometheus lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time.

# Micrometer is the metrics library inside Spring Boot Actuator. One dependency adds the Prometheus format, and one line in application.yaml exposes the endpoint
cd ~/spring-ms
grep -B1 -A2 'micrometer-registry-prometheus' pom.xml
sed -n '/^management:/,/http.server.requests/p' src/main/resources/application.yaml

# Read the endpoint inside the pod, on the management port 8081
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/prometheus | head -3
oc exec deploy/hello-microservice -- curl -s localhost:8081/actuator/prometheus \
    | grep -E '^jvm_memory_used_bytes.*area="heap"|^http_server_requests_seconds_count'

# The Route goes to port 8080, so the metrics stay private
curl -s -o /dev/null -w '%{http_code}\n' \
    http://hello-microservice-jegan.apps.ocp4.palmeto.org/actuator/prometheus
