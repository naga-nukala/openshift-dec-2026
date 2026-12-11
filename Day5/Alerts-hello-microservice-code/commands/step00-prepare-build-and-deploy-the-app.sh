# Alerts lab
# Commands for Step 0, copied from the lab handout.
# Paste them one block at a time.

rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/

oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc new-app --image-stream=hello-microservice:latest --name=alert-sink
oc rollout status deploy/hello-microservice
oc rollout status deploy/alert-sink
oc expose svc/hello-microservice --port=8080
curl -s http://hello-microservice-jegan.apps.ocp4.palmeto.org/greet?lang=fr

cd ~/openshift-dec-2026/Day5/Alerts-hello-microservice-code
oc apply -f openshift/hello-metrics-service.yaml
oc apply -f openshift/hello-servicemonitor.yaml
