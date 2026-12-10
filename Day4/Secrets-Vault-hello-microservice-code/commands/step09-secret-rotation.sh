# Secrets and Vault lab
# Commands for Step 9, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Print every Deployment's fingerprint. All five show the old passwords
for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    echo "$d $(oc exec deploy/$d -c hello-microservice -- curl -s localhost:8080/secret \
        | jq -r .passwordFingerprint)"
done

# Change both passwords: version 2 in Vault, and the plain Kubernetes Secret
oc exec vault-cli -- vault kv put secret/jegan/hello username=hello_app password=Vault-Passw0rd-v2
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v2 \
    --dry-run=client -o yaml | oc apply -f -

# Wait two minutes, do nothing else, and print again
sleep 120
for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    echo "$d $(oc exec deploy/$d -c hello-microservice -- curl -s localhost:8080/secret \
        | jq -r .passwordFingerprint)"
done

# Three apps still have the old password in memory. Ask them to reload with /actuator/refresh, then print again
for d in hello-microservice hello-eso hello-scv; do
    oc exec deploy/$d -c hello-microservice -- curl -s -X POST localhost:8081/actuator/refresh; echo
done
for d in hello-microservice hello-eso hello-vso hello-agent hello-scv; do
    echo "$d $(oc exec deploy/$d -c hello-microservice -- curl -s localhost:8080/secret \
        | jq -r .passwordFingerprint)"
done
