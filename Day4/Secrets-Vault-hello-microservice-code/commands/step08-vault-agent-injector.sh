# Secrets and Vault lab
# Commands for Step 8, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Create the Deployment, give it the service account Vault trusts, and point Spring Boot at /vault/secrets/:
mkapp hello-agent
oc rollout pause deploy/hello-agent
oc set serviceaccount deploy/hello-agent hello-vault
oc set env deploy/hello-agent SPRING_CONFIG_ADDITIONAL_LOCATION=optional:file:/vault/secrets/

# Write the annotations to a patch file. The {{ }} template is for the Vault Agent, not for your shell:
cat > hello-agent-patch.yaml <<EOF
spec:
  template:
    metadata:
      annotations:
        vault.hashicorp.com/agent-inject: "true"
        vault.hashicorp.com/role: "jegan-hello"
        # OpenShift: let the SCC choose the UID instead of the agent's default 100
        vault.hashicorp.com/agent-set-security-context: "false"
        # KV secrets have no lease, so re-read them every 30 seconds
        vault.hashicorp.com/template-static-secret-render-interval: "30s"
        vault.hashicorp.com/agent-inject-secret-application.properties: "secret/data/jegan/hello"
        vault.hashicorp.com/agent-inject-template-application.properties: |
          {{- with secret "secret/data/jegan/hello" -}}
          db.username={{ .Data.data.username }}
          db.password={{ .Data.data.password }}
          {{- end }}
        # After each render, ask the app to reload.
        # "|| true": the app is not up yet at the first render
        vault.hashicorp.com/agent-inject-command-application.properties: >-
          wget -qO- --header="Content-Type: application/json" --post-data="{}"
          http://localhost:8081/actuator/refresh || true
EOF
oc patch deploy/hello-agent --patch-file=hello-agent-patch.yaml
oc rollout resume deploy/hello-agent
oc rollout status deploy/hello-agent

# Look at what the webhook did to the pod:
oc get pods -l app=hello-agent
JP='{.items[0].spec.initContainers[*].name} | {.items[0].spec.containers[*].name}{"\n"}'
oc get pod -l app=hello-agent -o jsonpath="$JP"
oc exec deploy/hello-agent -c hello-agent -- cat /vault/secrets/application.properties
show hello-agent
oc logs deploy/hello-agent -c vault-agent | grep -E 'rendered|executing'
