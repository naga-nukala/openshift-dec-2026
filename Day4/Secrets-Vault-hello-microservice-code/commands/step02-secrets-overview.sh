# Secrets and Vault lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Create the database Secret. --type=kubernetes.io/basic-auth makes the API server insist on the username and password keys:
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v1

# Step 2: Secrets overview
oc apply -f hello-api-key.yaml

# Look at what is stored, and decode it:
oc get secrets
oc get secret hello-db -o jsonpath='{.data}'; echo
oc get secret hello-db -o jsonpath='{.data.password}' | base64 -d; echo
oc extract secret/hello-db --to=-

# Check who may read it. You are project admin. The default service account, which every pod in the project runs as unless told otherwise, may not:
oc auth can-i get secrets
oc auth can-i get secrets --as=system:serviceaccount:jegan:default
oc auth can-i get configmaps --as=system:serviceaccount:jegan:default

# ADMIN Check whether the cluster encrypts Secrets in etcd. An empty answer or identity means base64 is all that stands between an etcd backup and your passwords:
oc get apiserver cluster -o jsonpath='{.spec.encryption.type}'; echo
JP='{range .items[0].status.conditions[?(@.type=="Encrypted")]}'
JP+='{.reason}{"\n"}{.message}{"\n"}{end}'
oc get openshiftapiserver -o=jsonpath="$JP"
