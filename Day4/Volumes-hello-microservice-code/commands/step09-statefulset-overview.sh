# Volumes lab
# Commands for Step 9, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# A StatefulSet gives each pod a fixed name and its own PVC. Apply one with two pods
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/openshift
oc apply -f hello-statefulset.yaml
oc rollout status statefulset/web
oc get pods,pvc -l app=web

# Each pod writes its name to its own disk. Delete web-0: it comes back with the same name and the same disk
oc exec web-0 -- sh -c 'hostname > /data/who.txt'
oc exec web-1 -- sh -c 'hostname > /data/who.txt'
oc delete pod web-0 --wait
oc wait --for=condition=Ready pod/web-0 --timeout=180s
oc exec web-0 -- cat /data/who.txt
oc exec web-1 -- cat /data/who.txt
