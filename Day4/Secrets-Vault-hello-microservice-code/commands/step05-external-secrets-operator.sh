# Secrets and Vault lab
# Commands for Step 5, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# ESO copies Vault data into a normal Kubernetes Secret. Create the SecretStore (where Vault is, how to log in) and the ExternalSecret (which fields go into the Secret hello-db-eso). Wait for each to be Ready
cd ~/openshift-dec-2026/Day4/Secrets-Vault-hello-microservice-code/openshift
oc apply -f eso-secretstore.yaml
oc wait --for=condition=Ready secretstore/vault --timeout=120s
oc apply -f eso-externalsecret.yaml
oc wait --for=condition=Ready externalsecret/hello-db-eso --timeout=120s
oc extract secret/hello-db-eso --to=-

# The Secret exists now. Create hello-eso and mount it, exactly as in Step 2
oc create deployment hello-eso \
    --image=image-registry.openshift-image-registry.svc:5000/jegan/hello-microservice:latest
oc set probe deploy/hello-eso --readiness \
    --get-url=http://:8081/actuator/health/readiness --initial-delay-seconds=5
oc set volume deploy/hello-eso --add --name=db --type=secret \
    --secret-name=hello-db-eso --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-eso
oc exec deploy/hello-eso -c hello-microservice -- curl -s localhost:8080/secret; echo
