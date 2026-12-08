# Day 1

## Info - Hypervisor Overview
<pre>
- Virtualization technology, this helps us run multiple OS on the same laptop/desktop/workstation/server
- there are 2 types of virtualization softwares
  1. Type 1 - a.k.a Bare Metal Hypervisors
     - The Hypervisor itself acts as a tiny OS
     - ideal for Servers & Workstations
     - provides near-native hardware performance
     - examples
       - KVM ( Linux Distributions )
       - Hyper-V ( Windows Servers )
       - VMWare vSphere ( vCenter )
  2. Type 2 - a.k.a Hosted Hypervisors
     - This type of Hypervisor software are installed on top of some Host OS ( Windows,Linux, Mac )
     - ideal for Laptops, Desktops & Workstations
     - there would be a slight performance degradation
- The OS that runs within the Virtual Machine(VM) is called Guest OS ( Linux, Windows, Mac )
- each VM represents one fully functional OS
- each VM gets its own dedicated Hardware resources like
  - CPU
  - RAM
  - Storage
  - etc
  - hence, this type of virtualization is called heavy-weight virtualization
- virtualization technology disrupted the way IT industry worked in the past
</pre>

## Info - Containerization
<pre>
- this is light-weight application virtualization technology that works on top a Linux Kernel
- Linux Kernel support 2 features that makes containerization possible
  1. Namespace
     - this helps in isolating one container from the other
  2. Control Groups ( CGroups )
     - this helps in applying resource quota restriction on the container level
     - example
       - how much CPU one container can utilize at the max can be controlled
       - how much RAM & Storage one container can utlized at the max can be controlled
- is a linux technology
- Container Runtime
  - is a low-level software that depends on Linux Kernel to manage containers and images
  - it is not so user-friendly, hence end-user normally don't use it directly
  - examples
    - cRun, runC, CRI-O
- Container Engine
  - is a high-level software that depends on Container Runtimes to manage containers and images
  - it is very user-friendly, hence end-users only tend to use the Container engines
  - examples
    - Docker
      - uses runC Container Runtime
    - Podman
      - uses cRun/CRI-O Container Runtime
  
</pre>

## Info - Docker Registries
<pre>
- Docker supports 3 types of Docker Registries
  1. Local Docker Registry ( this is a folder created by Server to manage images and containers )
  2. Private Docker Registry ( Can be setup using JFrog Artifactory or Sonatype Nexus )
  3. Remote Docker Registry ( Docker Hub Website )
</pre>

## Info - Docker Overview
<pre>
- Docker is developed in Golang by a organization called Docker Inc
- Docker comes in 2 flavours
  1. Docker Community Edition - Docker CE
  2. Docker Enterprise Edition - Docker EE
</pre>

## Info - Container vs Virtual Machine (OS)
<pre>
What is common?
- Container gets its own IP address just like VMs get an IP Address
- Container has its own file system ( files & folders ) just like VM
- Container has its own Network Stack just like VM
- each Container has its own Port range 0-65535 just like VMs
What a container is not ?
- Container is not an Operating System
- though it looks like one
- Container don't have their own dedicated Hardware resources but VMs have
- Container don't have their own OS Kernel, but Guest OS running inside VMs have their own Kernel
- every VM represents a fully functional Operating System
- every container represents one single application, because container is an application process
  that runs in a separate namespace
- all container that runs in a linux machine shares the H/W resources from the underlying Host OS
</pre>

## Info - Docker vs Podman
<pre>
- Docker allows containerized application to run as root user
- Podman is rootless, i.e regular applications are allowed to run as only non-root user
- Docker follows client/server architecture, while Podman is a stand-alone tool
- Docker organizes container images in server wide location, while Podman maintains images on user-leve
- When one linux user creates a container, other users on the same OS can view/edit/delete thoss containers in Docker
- When one linux user download a container images, other users can view/edit/delete those images in Docker
- As Podman maintains images and containers on user-level, container created by one user is not visible for other users
- Same way, Podman images are only visible for those users who downloaded it, other users on the same machine can't view/manage them
</pre>

## Info - Skopeo Overview
<pre>
- Skopeo is a command-line tool for working with container images and registries without a daemon 
  and without pulling images to local storage. 
- Red Hat maintains it alongside Podman and Buildah, and it ships in RHEL and the OpenShift client tooling
- Why should I use Skopeo instead of Podman/Docker
  - Podman/Docker pull plus push downloads every layer to disk and needs storage
  - Skopeo streams layers registry to registry, skips layers the target already has, and runs fine in a CI pod with no root and no daemon
</pre>

## Info - Buildah Overview
<pre>
- Buildah is a command-line tool for building OCI container images without a daemon
- It can run rootless, and it doesn't need a Containerfile, though it reads one fine
- Red Hat maintains it with Podman and Skopeo, and Podman's own podman build uses Buildah's code
</pre>

## Lab - Creating a docker container and run it the background
```
docker run -dit --name jegan-c1 --hostname jegan-c1 ubuntu:latest /bin/bash
```

In the command above
<pre>
run - creates a new containers and start it
dit - daemon/background interative terminal
jegan-c1 - name of the container as referred by docker internal
jegan-c1 - hostname of the container, used as an alternate to IP address
ubuntu:latest - docker container image name, latest/tag is the version of the container image
/bin/bash - we would like launch a bash terminal as the default application inside terminal
</pre>


Listing all currently running containers
```
docker ps
```

## Lab - Creating a container with resource upper limits
```
docker run -dit --name jegan-c2 --hostname jegan-c2 --cpus=1.5 --memory=64m --memory-swap=64m ubuntu:latest /bin/bash
```
List and see the running containers 
```
docker ps
```

## Lab - Download container image from Remote Registry to Local Registry
```
docker pull redis:alpine3.22
```

## Lab - Downloading container images using Podman
```
podman pull registry.access.redhat.com/ubi9/openjdk-17-runtime:1.24-7
podman pull docker.io/nginx:latest
```

Listing images
```
podman images
```

## Lab - Creating a container in Podman
```
podman run -d --name jegan-web1 --hostname jegan-web1 docker.io/nginx:latest
```

List running containers
```
podman ps
```

## Lab - Inspect container images
```
docker image inspect nginx:latest
podman image inspect docker.io/nginx:latest
```

## Lab - Deleting Containers and Images
```
podman images
podman ps

podman stop jegan-web1 && podman rm jegan-web1
podman rmi docker.io/nginx:latest
Port Forwarding

docker images
docker ps

docker stop jegan-web1 && docker rm jegan-web1
docker rmi nginx:latest
```

## Lab - Start, Stopping and Restarting containers

Stopping a running container
```
podman ps
podman stop jegan-web1

docker ps
docker stop jegan-web1
```

Starting exited container
```
# Listing all containers including the ones not running
podman ps -a
podman start jegan-web1
podman ps

docker ps -a
docker start jegan-web1
ps
```

Restarting containers
```
podman restart jegan-web1
docker restart jegan-web1
```

## Lab - Getting inside a container shell
```
podman ps
podman exec -it jegan-c1 /bin/bash
hostname -i
hostname
ls
exit

docker ps
docker exec -it jegan-c1 /bin/bash
hostname -i
hostname
exit
```

## Lab - Checking logs
```
docker run -d --name jegan-web1 --hostname jegan-web1 nginx:latest
podman run -d --name jegan-web1 --hostname jegan-web1 nginx:latest

docker logs jegan-web1
podman logs jegan-web1
```

## Lab - Renaming a container
```
docker rename <old-container-name> <new-container-name>
podman rename <old-container-name> <new-container-name>
```

## Info - Volume Mounting
<pre>
- Container are used as a temporary resource, hence application data including logs ideally has a longer live time compared to the container itself
- as Containers are created on need basis and destroyed once we are done with it, hence we need to persist the data in an external storage
- External storage is referred as Volume(Disk/Storage)
</pre>

## Lab - Mouting an external disk path inside container to persist the container application data externally
```
mkdir ~/nginx
echo "Nginx Works !" > ~/nginx/index.html
docker run -d --name jegan-nginx --hostname jegan-nginx -v ~/nginx:/usr/share/nginx/html nginx:latest

docker inspect jegan-nginx | grep IPA
curl http://172.17.0.4:80

# Change the local index.hmlt file in your lab machine and nginx web server should server your local index.html file
echo "My Nginx web server works - serving page from my home directory" > ~/nginx/index.html
curl http://172.17.0.4:80
```

## Lab - Copying a file from local machine to a container
Let's create a new container
```
docker run -d --name jegan-nginx --hostname jegan-nginx nginx:latest
```

Let's list the container
```
docker ps | grep jegan
docker ps -f "name=jegan"
```

Let's create an index html page
```
echo "Welcome to Nginx home page !" > index.html
docker cp index.html jegan-nginx:/usr/share/nginx/html/index.html
```

Find the IP Address of the container
```
docker inspect jegan-nginx | grep IPA
docker inspect -f {{.NetworkSettings.Networks.bridge.IPAddress}} jegan-nginx
```

Test if the copied web page is served by nginx web server
```
curl http://172.17.0.2:80
```

## Lab - Setting up a load-balancer with port-forward 

Let's create 3 web server containers
```
docker run -d --name jegan-nginx1 --hostname jegan-nginx1 nginx:latest
docker run -d --name jegan-nginx2 --hostname jegan-nginx2 nginx:latest
docker run -d --name jegan-nginx3 --hostname jegan-nginx3 nginx:latest
```

Let's create a load balancer container
```
docker run -d --name jegan-lb --hostname jegan-lb -p 9000:80 nginx:latest
```

We need to find the IP addresses of our web server containers to configure in the load balancer container
```
docker inspect -f {{.NetworkSettings.Networks.bridge.IPAddress}} jegan-nginx1
docker inspect -f {{.NetworkSettings.Networks.bridge.IPAddress}} jegan-nginx2
docker inspect -f {{.NetworkSettings.Networks.bridge.IPAddress}} jegan-nginx3
```

We need to configure the loadbalancer with the above IPs as backend endpoints
```
user  nginx;
worker_processes  auto;

error_log  /var/log/nginx/error.log notice;
pid        /run/nginx.pid;


events {
    worker_connections  1024;
}

http {
    upstream myapp1 {
        server 172.17.0.2:80;
        server 172.17.0.3:80;
        server 172.17.0.4:80;
    }

    server {
        listen 80;

        location / {
            proxy_pass http://myapp1;
        }
    }
}
```

We need to copy the nginx.conf file from local machine to the lb container
```
docker cp nginx.conf jegan-lb:/etc/nginx/nginx.conf
```

To apply the config changes, we need to restart the load balancer container
```
docker restart nginx-lb
docker ps
```

Optionally, we can also customize the webserver pages
```
echo "Web Server 1" > index.html
docker cp index.html jegan-nginx1:/usr/share/nginx/html/index.html

echo "Web Server 2" > index.html
docker cp index.html jegan-nginx2:/usr/share/nginx/html/index.html

echo "Web Server 3" > index.html
docker cp index.html jegan-nginx3:/usr/share/nginx/html/index.html
```

Now you can access the load balancer from your lab machine web browser ( observe the round robin algorithm in action )
```
http://192.168.11.202:9000
http://192.168.11.202:9000
http://192.168.11.202:9000

```

