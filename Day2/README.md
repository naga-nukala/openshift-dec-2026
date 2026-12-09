# Day 2

## Info - Container Orchestration Platform 
<pre>
- The motivation for using Container Orchestration Platform are
  - in-built load-balancing
  - in-built monitoring features
  - self-heals our application what it aborts, crashes, becomes non-responsive, etc.,
  - provides all features to make our application Highly Available (HA)
  - it has features to expose your application for internal only consumption or to external world
  - in-built scale up/down, i.e when the user traffic to your application increases, it can automatically
    add additional application instances, similarly when the traffic comes down, it can scale down remove
    idle application instances within a safe  limit/range
  - rolling update
    - is a way one can upgrade their application from one version to other within minimal or no down time
  - service discovery
  - deployment strategies
    - blue/green
    - canary, etc.,
- examples
  - Docker SWARM
  - Kubernetes
  - Rancher
  - Red Hat Openshift
  - eks
  - aks
  - ROSA
  - ARO
</pre>

## Info - Docker SWARM
<pre>
- is a Docker Inc's native Container Orchestration Platform
- hence, it only supports Docker containerized application workloads
- it is light-weight setup
- easy to install, easy to learn
- ideal for dev/qa environment
- it is not production-grade
</pre>

## Info - Kubernetes
<pre>
- it is a Container Orchestration Platform from Google
- Google developed this for their internal use in the name borg
- Google used it internal for long time before they decided to make it an opensource
- Google refactored/refined borg and made it as an opensource project by donating it
  to Cloud Native Cloud Foundation (CNCF)
- ever since it is one of the most robust opensource Container Orchestration platform
- it works as a Cluster of many server(node)
- node can be a Physical Server, Virtual Machine, ec2 instance from AWS, azure VM, etc.,
- there are 2 types of nodes
  1. Master Node
     - Control Plane components will be running
  2. Worker Node
     - User application will be deployed in this
- there can be multiple master and worker nodes
- to make it more Highly available, multiple master nodes in odd number can be added to the cluster
- Control Plane Components supports the Container Orchestration features
- Control Plane Components manages the user applications that are deployed in the cluster
- Generally, master nodes won't allow deploying user applications, but it can be configured to allow
  user application on master nodes as well
- it is a command-line only tool
- application are deployed as Pod
- Pod is the smallest unit that can be deployed into Kuberentes
- Pod is a logical group of containers
- each Pod has atleast 2 containers
  1. application container
  2. Secret hidden Infra Container called pause container ( it provides networking )
- Unlike Docker/Podman containers where each containers get an IP address, in Kuberentes
  IP address is assigned only the Pod level
- all the containers in the same Pod will share/get the same IP address
- Kubernetes also provides ways to extend K8s API and features
  - In order to add a new type of resource, we can create a Custom Resource Definition (CRD)
  - In order to manage our custom resource, we can provide a Custom Controller
  - One or more Custom Resources & one or more Custom Controllers can be packaged as Kubernetes Operators
  - Kubernetes Operators can be developed in
    - Operator SDK using Golang or Ansible or Python Kubernetes Operator Framework
- In Kubernetes
  - we can install any linux distribution of our choice into master and worker nodes
  - we can install any container runtime that implements the Container Runtime Interface(CRI) used by kubelet
</pre>

## Info - Control plane components
<pre>
- Control plane components are called static pods
1. API Server ( Pod )
2. etcd key/value datastore (Pod)
3. Scheduler (Pod)
4. Controller Manager(s) - Collection of many Controller (Pod)
</pre>

## Info - Kubelet Container Agent
<pre>
- is a service that runs in every node ( master and worker )
- Kubelet agent start the control plane components
- /etc/kubernetes/manifests in every node
- In master nodes, the /etc/kubernetes/manifests folder has yml to create api-server, etcd, controller-managers and the scheduler
- this keeps monitoring all the Pods running on the current node and it reports the status to API Server via REST calls
  in regular interval like a heart-beat notification
</pre>

## Info - API Server
<pre>
- has REST API's for all the features supported by Kubernetes/Openshift
- it is the heart & brain of Kubernetes & Openshift
- it maintains the cluster and application status in the etcd database
- API Server is the only component that has read/write access to the etcd database
- Whenever API Server makes a change in etcd database it results in triggering an event 
</pre>

## Info - etcd
<pre>
- it is an independent opensource distributed key/value database used by Kubernetes & Openshift
- it generally works as a cluster ( group of etcd instances )
- when etcd forms a cluster, each etcd will synchronize data between them
- to form a minimal cluster, we need atleast 3 instances
</pre>

## Info - Scheduler
<pre>
- it is responsible to identify a healthy node where any new Pod can be deployed
- Scheduler notifies the API Server with its scheduling recommendations as a REST call
</pre>

## Info - Red Hat Openshift 
<pre>
- Red Hat Openshift is Red Hat's distribution of Kubernetes
- Openshift is developed on top of opensource Kubernetes with many addition features
- Features in Openshift
  - Build
  - BuildConfig
  - DeploymentConfig
  - Route
  - Project
  - ImageStream
  - Webconsole (GUI)
  - User Management
  - S2I ( Source to Image )
  - comes to Internal Image Registry out of the box
- Openshift only support CRI-O Container Runtime unlike Kubernetes
- Openshift Master Nodes
  - we can only install Red Hat Enterprise Core OS (RHCOS) 
- Openshift Worker Nodes
  - we can between RHEL or RHCOS in case of worker nodes
- In Openshift, ports upto 1024 are reserved for internal use
- Core OS restricts certain folder with read-only access like /var, /bin, /usr/bin, etc
</pre>


## Info - Kubernetes and Openshift tools
<pre>
kubeadm 
- is an administration tool used to setup Kubernetes
- helps in boostrapping master nodes
- helps in joining worker nodes to the cluster
- helps in removing worker/master nodes from the cluster
kubectl
- is a Kubernetes client tool, this is what we use almost all the time
  to deploy and manage applications in Kubernetes
oc 
- is the client tool used in Openshift
- it combines kubeadm and kubectl
oc & kubectl
- both make REST call to API Server for all command executed using these tools
</pre>

## Lab - Where can I locate the Openshift credentials and access details
```
cat ~/openshift.txt

oc whoami
oc whoami --show-server
oc whoami --show-console 
```

## Lab - Login to Openshift from CLI
```
# Server 1 ( 192.168.11.201 )
oc login -u kubeadmin -p sv3Je-M2IaS-qLuXw-gIuPU https://api.ocp4.palmeto.org:6443 --insecure-skip-tls-verify=true

# Server 2 ( 192.168.11.202 )
oc login -u kubeadmin -p M5wF7-CwiWW-Xuofx-eWA5p https://api.ocp4.palmeto.org:6443 --insecure-skip-tls-verify=true
```

## Lab - Listing the Openshift cluster nodes
```
oc version
kubectl version

oc get nodes
oc get nodes -o wide
```

## Lab - Finding meta-data about nodes
```
oc describe node/master01.ocp4.palmeto.org
oc describe node/master02.ocp4.palmeto.org
oc describe node/master03.ocp4.palmeto.org
oc describe node/worker01.ocp4.palmeto.org
oc describe node/worker02.ocp4.palmeto.org
oc describe node/worker03.ocp4.palmeto.org
```

## Lab - Switching betwen project in CLI
```
oc project default
oc project jegan
```

## Lab - Finding current active project
```
oc project
```

## Lab - Deleting a project ( Make sure you are only deleting the project you created )
```
oc delete project jegan
```

## Lab - Create a project to deploy applications into it
```
oc new-project jegan
```

## Lab - Deploying our first application into Openshift from CLI using imperative approach
Replace 'jegan' with your project name
```
oc project jegan
oc describe imagestream/bitnami-nginx -n openshift
oc create deploy nginx --image=image-registry.openshift-image-registry.svc:5000/openshift/bitnami-nginx:1.25 --replicas=3
```

List all deployment under your project
```
oc get deployments
oc get deployment
oc get deploy
```

List all replicasets
```
oc get replicasets
oc get replicaset
oc get rs
```

List all pods
```
oc get pods
oc get pod
oc get po
```

Listing multiple resources
```
oc get deploy,rs,po
```

Listing pods and seeing their IP address and the nodes where they are running
```
oc get pods -o wide
```

## Lab - Finding more details about a deployment, replicaset or a pod
```
oc project jegan
oc describe deploy/nginx
oc describe rs/nginx-78667dbbbb
oc describe pod/nginx-78667dbbbb-bm9nt
```

## Lab - Editing deploy,rs,po
```
oc project jegan
oc edit deploy/nginx
oc edit rs/nginx-78667dbbbb
oc edit pod/nginx-78667dbbbb-bm9nt
```

## Lab - Delete a deploy,rs,po
```
oc delete deploy/hello
oc delete rs/nginx-78667dbbbb
oc delete pod/nginx-78667dbbbb-bm9nt
```

## Lab - Understand the use of labels
```
oc project jegan
oc get deploy --show-labels
oc get rs --show-labels
oc get pods --show-labels

# Observe the selector section in the describe output of each command below
oc describe deploy/nginx
oc describe rs/nginx-78667dbbbb
oc describe pod/nginx-78667dbbbb-bm9nt
```

How Deployment Controller will identify the pods that belongs to a particular deployment.  Each deployment
has a selector label, using the labels as selector it will identify the pods under a deployment
```
oc get pods --show-labels -l app=nginx
oc get pods --show-labels -l app=hello
```

How ReplicaSet Controller will identify the pods that are managed by it. Each replicaset has a sector label,
using the the labels are selector it will identify the pods under a ReplicaSet
```
oc describe rs/nginx-78667dbbbb
oc get pods --show-labels -l app=nginx,pod-template-hash=78667dbbbb

oc describe rs/hello-fcbdc9989
oc get pods --show-labels -l app=hello,pod-template-hash=fcbdc9989
```

## Lab - Scale up/down a deployment 
Scale up - add more pods to handle multiple current access
```
oc get deploy
oc scale deploy/nginx --replicas=5
oc get pods
```

Scale down - reduce pods as there is not much user traffic
```
oc get deploy
oc scale deploy/nginx --replicas=3
oc get pods
```

## Lab - Getting inside the pod shell
```
# This will take inside a randomly selected nginx pod shell
oc rsh deploy/nginx
hostname
hostname -i
ls
exit

# This will take inside a specific pod shell
oc exec -it pod/nginx-78667dbbbb-bm9nt -- sh
hostname
hostname -i
ls
exit
```

## Lab - Creating a internal clusterip service for nginx deploy
```
oc project jegan
oc get deploy

# Create internal service, port 8080 is the port used by the nginx webserver internally, hence we can't change it
oc expose deploy/nginx --type=ClusterIP --port=8080

# Create an external route to access from outside the cluster
oc expose service/nginx 


oc get route
curl http://nginx-jegan.apps.ocp4.palmeto.org
```

## Lab - Building a custom image for a springboot application using Multi-stage Dockerfile
```
cd ~
git clone https://github.com/tektutor/spring-ms.git
cd spring-ms
cat Dockerfile

docker build -t tektutor/hello-microservice:1.0 .

docker run -d --name hello-jegan --hostname hello-jegan tektutor/hello-microservice:1.0
docker ps
docker inspect hello-jegan | grep IPA
curl http://172.17.0.25:8080
```
