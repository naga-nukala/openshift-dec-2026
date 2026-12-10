# Secrets and Vault lab
# Commands for Step 11, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Remove your Vault objects while the vault-cli pod still exists, then delete the project:
vault kv metadata delete secret/jegan/hello
vault delete auth/kubernetes/role/jegan-hello
vault policy delete jegan-hello-read
oc delete project jegan
rm -f hello-api-key.yaml hello-agent-patch.yaml

# ADMIN After the last class, remove the shared pieces:
helm uninstall vault -n vault && oc delete project vault
oc delete externalsecretsconfig cluster
oc -n external-secrets-operator delete subscription openshift-external-secrets-operator
oc -n openshift-operators delete subscription vault-secrets-operator
oc get csv -A | grep -Ei 'external-secrets|vault'    # delete the CSVs it lists
