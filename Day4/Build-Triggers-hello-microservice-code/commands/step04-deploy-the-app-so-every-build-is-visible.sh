# Build Triggers lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# When a Deployment is created from an image stream, oc new-app adds an image trigger annotation to it. Every successful build in the rest of this lab then rolls out new pods, and the Route shows you which code is live.
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
oc expose service/hello-microservice --port=8080
oc rollout status deployment/hello-microservice
HOST=$(oc get route hello-microservice -o jsonpath='{.spec.host}')
curl http://$HOST/

# Keep a second terminal open with this loop for the rest of the lab. It prints the greeting and the first 12 characters of the image digest that the Deployment runs. The code is the same in every build of this lab, so the greeting never changes; a new digest shows the moment each new build goes live:
HOST=$(oc get route hello-microservice -o jsonpath='{.spec.host}')
while true; do echo "$(date +%T) $(curl -s http://$HOST/) $(oc get deploy hello-microservice \
    -o jsonpath='{..image}' | grep -o 'sha256:.\{12\}')"; sleep 5; done
