# Secrets and Vault lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Create a Secret, look at it, and decode it
oc create secret generic hello-db --type=kubernetes.io/basic-auth \
    --from-literal=username=hello_app --from-literal=password=Passw0rd-v1
oc get secrets
oc get secret hello-db -o jsonpath='{.data}'; echo
oc extract secret/hello-db --to=-

# Who may read it? You may. The default service account, which every pod runs as, may not
oc auth can-i get secrets
oc auth can-i get secrets --as=system:serviceaccount:jegan:default
