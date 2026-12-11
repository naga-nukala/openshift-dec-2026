# Deployment Strategies lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time.

# Send a small share of users to the new version, watch it, then raise the share. A Route can split traffic by weight across up to 4 Services
oc set route-backends hello hello-blue=90 hello-green=10
oc set route-backends hello
sleep 5
for i in $(seq 100); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
oc set route-backends hello hello-blue=50 hello-green=50
sleep 5
for i in $(seq 100); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c
oc set route-backends hello hello-blue=0 hello-green=100
sleep 5
for i in $(seq 100); do curl -s http://hello-jegan.apps.ocp4.palmeto.org/version; done \
    | cut -d' ' -f1 | sort | uniq -c

# See the weights in the Route itself
oc get route hello -o jsonpath='{.spec.to}{"\n"}{.spec.alternateBackends}{"\n"}'
