# Day 5

## Lab - Build a spring-boot application and deploy into Openshift

Clone the sample springboot application
```
cd ~
git clone https://github.com/tektutor/spring-ms.git
cd spring-ms
mvn package

ls -lh spring-hello-1.0.jar target/spring-hello-1.0.jar
```

Run the application locally
```
java -jar target/spring-hello-1.0.jar
```

Create a Containerfile
<pre>
FROM registry.access.redhat.com/ubi9/openjdk-21-runtime:latest
LABEL app=hello-microservice version=1.0
WORKDIR /deployments
COPY --chown=185:0 target/spring-hello-1.0.jar /deployments/app.jar
USER 185
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/deployments/app.jar"]
</pre>

Build the image
```
buildah build -f Containerfile -t tektutor/hello-microservice:1.0 .
buildah images
```

Test the image
```
podman run -d --name hello -p 8080:8080 --user 1000680000:0 quay.io/tektutor/hello-microservice:1.0
curl http://localhost:8080/
podman logs hello | tail -3
podman rm -f hello
```

Push the image
```
buildah login quay.io
buildah push quay.io/tektutor/hello-microservice:1.0
```

Inspect the image
```
skopeo inspect docker://quay.io/tektutor/hello-microservice:1.0

 skopeo inspect --config docker://$IMAGE | jq '.config | {User, ExposedPorts, WorkingDir, Entr
ypoint}'

skopeo inspect --format '{{.Digest}}' docker://$IMAGE

skopeo list-tags docker://quay.io/$QUAY_USER/hello-microservice
```

Import the image into Openshift
```
oc patch configs.imageregistry.operator.openshift.io/cluster \
--type=merge --patch '{"spec":{"defaultRoute":true}}'

oc new-project jegan
export REGISTRY=$(oc get route default-route -n openshift-image-registry \
--template='{{ .spec.host }}')
echo $REGISTRY

skopeo login -u $(oc whoami) -p $(oc whoami -t) --tls-verify=false $REGISTRY

skopeo copy --dest-tls-verify=false \
docker://$IMAGE \
docker://$REGISTRY/$PROJECT/hello-microservice:1.0

oc get imagestream hello-microservice
skopeo inspect --tls-verify=false --format '{{.Digest}}' \
docker://$REGISTRY/$PROJECT/hello-microservice:1.0
```

Deploy the application into openshift
```
oc new-app --image-stream=hello-microservice:1.0 --name=hello-microservice
oc expose service/hello-microservice
oc get pods,svc,route
```

