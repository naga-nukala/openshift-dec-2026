# Day 3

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

## Lab - 
