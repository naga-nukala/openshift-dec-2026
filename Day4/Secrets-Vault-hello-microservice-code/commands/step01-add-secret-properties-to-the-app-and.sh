# Secrets and Vault lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Optional local check, if you have Java 21 and Maven:
mvn -q package -DskipTests
DB_USERNAME=hello_app DB_PASSWORD=Passw0rd-v1 java -jar target/spring-hello-1.0.jar &
curl -s localhost:8080/secret; echo
echo -n Passw0rd-v1 | sha256sum | cut -c1-8
kill %1

# Build and deploy in a new project, as in the ConfigMaps lab:
oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc set probe deploy/hello-microservice --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc rollout status deploy/hello-microservice

# Define three shell helpers. You use them in every later step. mkapp creates another Deployment from the image you just built, show calls /secret inside a pod, and fp computes a fingerprint on your workstation:
IMG=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
mkapp() { oc create deployment $1 --image=$IMG &&
    oc set probe deploy/$1 --readiness --initial-delay-seconds=5 \
      --get-url=http://:8081/actuator/health/readiness; }
show() { oc exec deploy/$1 -c $1 -- curl -s localhost:8080/secret; echo; }
fp() { echo -n "$1" | sha256sum | cut -c1-8; }
show hello-microservice
