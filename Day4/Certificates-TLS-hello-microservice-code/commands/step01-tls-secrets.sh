# Certificates and TLS lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Make a CA and a server certificate for the Service hello-server
mkdir -p ~/tls-lab && cd ~/tls-lab
openssl req -x509 -newkey rsa:2048 -nodes -days 365 -keyout ca.key -out ca.crt \
    -subj "/CN=Lab CA" -addext "basicConstraints=critical,CA:TRUE"
openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=hello-server"
printf "subjectAltName=DNS:hello-server,DNS:localhost\n" > server.ext
openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 30 \
    -extfile server.ext -out server.crt

# Store the certificate and key in a TLS Secret. The CA certificate is public: put it in a ConfigMap
cd ~/tls-lab
oc create secret tls hello-server-cert --cert=server.crt --key=server.key
oc create configmap lab-ca --from-file=ca.crt
oc get secret hello-server-cert
