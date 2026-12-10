# Secrets and Vault lab
# Commands for Before you start, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Fresh clone, then copy in the solution files: DbProperties.java, SecretController.java (/secret), Spring Cloud Vault in pom.xml (off until Step 8) and the configtree import of /etc/secrets/ in application.yaml
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026
git pull
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/solution
cp pom.xml Dockerfile ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/application.yaml ~/spring-ms/src/main/resources/

# Log in, create the project, build and deploy. oc login asks for your password
oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc delete project jegan --ignore-not-found
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
oc new-project jegan

cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc set probe deploy/hello-microservice --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -c hello-microservice -- curl -s localhost:8080/secret; echo
