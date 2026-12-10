# Certificates and TLS lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# The router ends TLS from the browser, then opens a new TLS connection to the pod. It trusts the service CA by itself
oc create route reencrypt hello-https --service=hello-https --port=8443
H=$(oc get route hello-https -o jsonpath='{.spec.host}')
curl -sk https://$H/tls | jq -c '{secure, server: .serverCertificate.subject}'
