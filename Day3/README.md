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
