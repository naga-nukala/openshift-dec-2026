# Secrets and Vault lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# VSO does the same as ESO, and can restart the app when the secret changes. Apply the connection, the auth and the VaultStaticSecret, then wait for the Secret hello-db-vso
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f vso-connection-auth.yaml
oc apply -f vso-vaultstaticsecret.yaml
until oc get secret hello-db-vso >/dev/null 2>&1; do sleep 3; done
oc extract secret/hello-db-vso --keys=password --to=-

# Create hello-vso and mount the Secret
oc create deployment hello-vso \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-vso --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-vso --add --name=db --type=secret \
    --secret-name=hello-db-vso --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-vso
oc exec deploy/hello-vso -c hello-microservice -- curl -s localhost:8080/secret; echo
