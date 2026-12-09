# openshift-dec-2026

## Server 1 
![server1](server1.png)

## Server 2 
![server2](server2.png)

## Pre-test url
<pre>
https://forms.cloud.microsoft/r/uJDHxfXWSX
</pre>

## Lab readiness ( Ubuntu Terminal )
```
# Terminal Tab 1 (Window)
docker --version
docker images
# In case you get permission denied error, type the below command to get it fixed
id # Most likely you joined docker user group but it wasn't refreshed yet, so docker group will be missing
newgrp docker
id  # This should show docker user group
docker images


# Terminal Tab 2 (Window)
podman version

# In case you see error/warning, you type exit command and type the other commands
exit

podman version
podman images
```
