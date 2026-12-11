# Deployment Strategies lab
# Commands for Step 0, copied from the lab handout.
# Paste them one block at a time.

# Fresh clone, then copy in the solution (the Sidecar Containers app plus VersionController.java)
rm -rf ~/spring-ms
git clone https://github.com/tektutor/spring-ms.git ~/spring-ms
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code/solution
cp pom.xml ~/spring-ms/
cp src/main/java/com/example/springboot/*.java ~/spring-ms/src/main/java/com/example/springboot/
mkdir -p ~/spring-ms/src/main/resources
cp src/main/resources/*.yaml ~/spring-ms/src/main/resources/

# Build v1 and tag it
oc login -u jegan --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
oc new-project jegan
cd ~/spring-ms
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc tag hello-microservice:latest hello-microservice:v1

# Change one line, build v2 and tag it
sed -i 's/"v1"/"v2"/' src/main/java/com/example/springboot/VersionController.java
grep 'VERSION =' src/main/java/com/example/springboot/VersionController.java
oc start-build hello-microservice --from-dir=. --follow
oc tag hello-microservice:latest hello-microservice:v2
oc set image-lookup hello-microservice
oc get istag
