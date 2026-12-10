# Build Triggers lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Create one random secret for GitHub and one for generic callers. The key must be WebHookSecretKey:
oc create secret generic hello-github-webhook \
    --from-literal=WebHookSecretKey=$(openssl rand -hex 20)
oc create secret generic hello-generic-webhook \
    --from-literal=WebHookSecretKey=$(openssl rand -hex 20)

# Add both triggers. allowEnv: true lets a generic caller pass build environment variables, which Step 9 uses:
oc patch bc/hello-microservice --type=json -p '[
    {"op":"add","path":"/spec/triggers/-","value":{"type":"GitHub",
      "github":{"secretReference":{"name":"hello-github-webhook"}}}},
    {"op":"add","path":"/spec/triggers/-","value":{"type":"Generic",
      "generic":{"secretReference":{"name":"hello-generic-webhook"},"allowEnv":true}}}]'

# Show the URLs. OpenShift prints <secret> in place of the real value:
oc describe bc/hello-microservice | grep -A2 Webhook

# Build the real URLs in shell variables:
BASE=https://api.cluster.example.com:6443/apis/build.openshift.io/v1/namespaces/jegan/buildconfigs/hello-microservice/webhooks
GH_SECRET=$(oc get secret hello-github-webhook -o jsonpath='{.data.WebHookSecretKey}' | base64 -d)
GEN_SECRET=$(oc get secret hello-generic-webhook -o jsonpath='{.data.WebHookSecretKey}' | base64 -d)
GH_URL=$BASE/$GH_SECRET/github
GEN_URL=$BASE/$GEN_SECRET/generic
echo $GH_URL
