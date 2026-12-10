# Day 3

## Info - Troubleshooting

#### Pod in Pending state
```
oc get pods -n jegan | grep Pending
oc describe pod/<pod-name> -n jegan

# Check of Insufficient CPU/memory, low resource, Not able to find a matching PV, nodes has untolerated taint
# Check due to your node affinity preference, scheduler has kept your pods in Pending state as
# there is no nodes meeting your criteria
```

### Pod in ImagePullBackOff
```
# Check if there is no typos in the image name
# May be the image registry is a private one, you need to provide login credentials via secrets
# You forgot to give the image tag, hence Openshift is looking for latest tag, while the registry doesn't have a latest tag
# Could be Network issue
# In case of Docker hub, may be you reached the rate pull limit
```

## Lab - Deploy application into Openshift in declarative style
```
oc delete project jegan
oc new-project jegan

oc create deploy nginx --image=image-registry.openshift-image-registry.svc:5000/openshift/bitnami-nginx:1.25 --replicas=3 -o yaml --dry-run=client

oc create deploy nginx --image=image-registry.openshift-image-registry.svc:5000/openshift/bitnami-nginx:1.25 --replicas=3 -o yaml --dry-run=client > nginx-deploy.yml

cat nginx-deploy.yml

# Create will assume whatever resources we are creating using the nginx-deploy.yml is not there already in the cluster
# in case one or more resources in the yaml is already there it reports error
# Normally, in the industry people using apply in the place of create always
oc create -f nginx-deploy.yml --save-config=true

oc get deploy,rs,po
```

## Lab - Declaratively create an internal clusterip service for nginx deployment
```
oc project jegan

oc expose deploy/nginx -o yaml --type=ClusterIP --port=8080 --dry-run=client
oc expose deploy/nginx -o yaml --type=ClusterIP --port=8080 --dry-run=client > nginx-clusterip-svc.yml

oc apply -f nginx-clusterip-svc.yml

oc get svc
```

## Lab - Declaratively create an external nodeport service for nginx deployment
Note
<pre>
- Kubernetes/Openshift reserves port 30000-32767 range for NodePort services
</pre>

```
oc project jegan

oc expose deploy/nginx -o yaml --type=NodePort --port=8080 --dry-run=client
oc expose deploy/nginx -o yaml --type=NodePort --port=8080 --dry-run=client > nginx-nodeport-svc.yml

oc delete -f nginx-clusterip-svc.yml
oc apply -f  nginx-nodeport-svc.yml

oc get svc

oc get nodes -o wide
curl http://<node-name>:<node-port-of-this-service>
curl http://master01.ocp4.palmeto.org:30820
```

## Lab - Declaratively create an external LoadBalancer service for nginx deployment
```
oc project jegan

oc expose deploy/nginx -o yaml --type=LoadBalancer --port=8080 --dry-run=client
oc expose deploy/nginx -o yaml --type=LoadBalancer --port=8080 --dry-run=client > nginx-nodeport-svc.yml

oc delete -f nginx-nodeport-svc.yml
oc apply -f  nginx-lb-svc.yml

oc get svc

oc get nodes -o wide
curl http://<lb-service-external-ip>:<service-port>
curl http://192.168.100.50:8080
```

## Lab - Declaratively create a route to access from outside the cluster
```

oc expose svc/nginx -o yaml --dry-run=client > nginx-route.yml
```

## Info - S2I
<pre>
- Deploying application directly from application code
- We can deploy our application by providing the GitHub, equivalent code repo url 
- There are many strategies
  - source
  - docker
  - custom
- BuildConfig
  - this will capture the github url
  - capture the strategy
  - output - image published into internal registry
  - followed -deploying application into openshift
- Build
  - is an instance of BuildConfig
  - Build Controller will create a Pod to run the application build
  - for each Build, it creates one Pod and application is compiled inside that Pod
- It will also create custom container image with our application packaged in it
- Using that custom image from internal registry, it will deploy our application
</pre>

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
export IMAGE=quay.io/tektutor/hello-microservice:1.0

skopeo login -u kubeadmin -p sv3Je-M2IaS-qLuXw-gIuPU --tls-verify=false $REGISTRY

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

curl http://hello-microservice-jegan.apps.ocp4.palmeto.org
```

## Lab - Ingress
```
cd ~/openshift-dec-2026
git pull
cd Day3/ingress
oc apply -f hello-deploy.yml
oc apply -f nginx-deploy.yml

oc apply -f nginx-svc.yml
oc apply -f hello-svc.yml

oc apply -f ingress.yml

oc describe svc/nginx
oc describe svc/hello

oc describe ingress/tektutor

curl http://tektutor.apps.ocp4.palmeto.org/hello
curl http://tektutor.apps.ocp4.palmeto.org/nginx
```

## Lab - S2I Source strategy
```
oc delete project jegan
oc new-project jegan

oc new-app --name=hello registry.access.redhat.com/ubi8/openjdk-17~https://github.com/tektutor/spring-ms.git --strategy=source
oc expose svc/hello

oc logs -f bc/hello
oc get route
curl http://hello-jegan.apps.ocp4.palmeto.org
```

## Demo - Deploying Sonatype nexus to setup as Maven mirror repository
```
oc new-project nexus
oc new-app docker.io/sonatype/nexus3:latest --name=nexus
oc expose svc/nexus --port=8081
oc rollout status deploy/nexus
oc exec deploy/nexus --cat /nexus-data/admin.pasword -n nexus; echo

oc get route
# http://nexus-nexus.apps.ocp4.palmeto.org/#preview/browse/welcome
# login credentials
# username - admin
# password - admin@123
```

## Lab - Faster S2I builds with a Maven mirror
```
oc new-project jegan

oc new-app registry.access.redhat.com/ubi8/openjdk-17~https://github.com/tektutor/psring-ms.git --name=hello
oc logs -f bc/hello
oc get bc,is,deploy,svc -l app=hello
oc expose svc/hello
curl -s http://$(oc get route hello -o jsonpath='{.spec.host}')/

# Observe how long normally a build takes without Maven mirror
oc get build hello-1 -o jsonpath='{.status.duration}{"\n"}'

# Point the builder at the mirror and add maven options
oc set env bc/hello \
  MAVEN_MIRROR_URL=http://nexus.nexus.svc.cluster.local:8081/repository/maven-public/ \
  MAVEN_ARGS_APPEND="-Dmaven.test.skip=true"

oc start-build hello --follow | grep -iE 'mirror|Downloaded from|BUILD'

# Buld once more and compare durations
oc start-build hello --wait
oc get builds -l buildconfig=hello
```

## Lab - Binary builds
Note
<pre>
- Build application jar on your laptop and send only the jar to Openshift
- Useful when your CI already built the jar, or when the cluster can't reach your Git server
</pre>

Create a binary buildconfig
```
oc project jegan
oc get imagestream

oc new-build --binary --name=hello-bin --image-stream=openjdk-17:latest
cd ~/spring-ms
mvn package -DskipTests
oc start-build hello-bin --from-file=target/spring-hello-1.0.jar --follow

# Deploy
oc new-app hello-bin --name=hello-bin
oc rollout status deploy/hello-bin
oc exec deploy/hello-bin -- ls -l /deployments

```

## Lab - TLS Re-encrypt termination
```
cd ~/openshift-dec-2026
git pull
cd Day3/tls-reencrypt-termination

oc new-project jegan-tls-demo
oc apply -f deploy.yml
oc rollout status deploy/tls-demo
curl -k https://tls-demo-jegan-tls-demo.apps.ocp4.palmeto.org
```

## Lab - TLS Passthrough termination
```
cd ~/openshift-dec-2026
git pull
cd Day3/tls-passthrough

oc new-project passthrough-demo

DOMAIN=$(oc get ingresses.config cluster -o jsonpath='{.spec.domain}')
HOST=passthrough-demo.$DOMAIN
echo $HOST        # passthrough-demo.apps.ocp4.palmeto.org

openssl req -x509 -newkey rsa:2048 -nodes -days 365 \
  -keyout tls.key -out tls.crt \
  -subj "/CN=$HOST" \
  -addext "subjectAltName=DNS:$HOST"

oc create secret tls passthrough-demo-cert --cert=tls.crt --key=tls.key
```

Run this by copy/paste on your terminal
```
cat <<EOF | oc apply -f -
apiVersion: v1
kind: ConfigMap
metadata:
  name: passthrough-demo-nginx
data:
  tls.conf: |
    server {
      listen 8443 ssl;
      server_name _;
      ssl_certificate     /etc/tls/tls.crt;
      ssl_certificate_key /etc/tls/tls.key;
      location / {
        default_type text/plain;
        return 200 "Hello from passthrough-demo: TLS ends in the pod\n";
      }
    }
---
apiVersion: v1
kind: Service
metadata:
  name: passthrough-demo
spec:
  selector:
    app: passthrough-demo
  ports:
    - name: https
      port: 8443
      targetPort: 8443
---
apiVersion: apps/v1
kind: Deployment
metadata:
  name: passthrough-demo
spec:
  replicas: 1
  selector:
    matchLabels:
      app: passthrough-demo
  template:
    metadata:
      labels:
        app: passthrough-demo
    spec:
      containers:
        - name: nginx
          image: registry.access.redhat.com/ubi9/nginx-124
          command: ["nginx", "-g", "daemon off;"]
          ports:
            - containerPort: 8443
          volumeMounts:
            - name: conf
              mountPath: /opt/app-root/etc/nginx.d
            - name: tls
              mountPath: /etc/tls
              readOnly: true
      volumes:
        - name: conf
          configMap:
            name: passthrough-demo-nginx
        - name: tls
          secret:
            secretName: passthrough-demo-cert
---
apiVersion: route.openshift.io/v1
kind: Route
metadata:
  name: passthrough-demo
spec:
  host: $HOST
  to:
    kind: Service
    name: passthrough-demo
  port:
    targetPort: https
  tls:
    termination: passthrough
    insecureEdgeTerminationPolicy: Redirect
EOF

oc rollout status deploy/passthrough-demo
```

Test it
```
curl --cacert tls.crt https://$HOST

# Prove that the certificate comes from the pod and not from the router
openssl s_client -connect $HOST:443 -servername $HOST </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer
```

# Test Http redirect - should see 302
curl -sI http://$HOST | head -3 

