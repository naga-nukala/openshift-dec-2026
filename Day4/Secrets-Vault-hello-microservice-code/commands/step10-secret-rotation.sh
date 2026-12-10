# Secrets and Vault lab
# Commands for Step 10, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Define a helper that prints every Deployment's fingerprint, and take a baseline:
fps() { for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    F=$(oc exec deploy/$d -c $d -- curl -s localhost:8080/secret | jq -r .passwordFingerprint)
    printf '%-20s %s\n' $d "$F"; done; }
fps
fp Vault-Passw0rd-v2; fp Passw0rd-v2

# Rotate. Write version 2 in Vault, and change the plain Kubernetes Secret too:
vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v2
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v2 \
    --dry-run=client -o yaml | oc apply -f -

# Wait two minutes and look again, without doing anything else:
sleep 120; fps
oc get pods -l app=hello-vso
oc extract secret/hello-db-eso --keys=password --to=-
oc exec deploy/hello-eso -- cat /etc/secrets/db/password; echo

# The two Kubernetes Secret apps have the new file but still hold the old value in memory, and Spring Cloud Vault read Vault only at startup. Refresh those three:
for d in hello-microservice hello-eso hello-scv; do
    R=$(oc exec deploy/$d -c $d -- curl -s -X POST localhost:8081/actuator/refresh)
    echo "$d $R"; done
fps
