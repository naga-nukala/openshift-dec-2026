# Using Certificates in Applications (hello-microservice): source code

Companion code for `Lab-Certificates-TLS-hello-microservice.pdf` (Day 4 add-on lab).

| Path | What it is | Lab step |
|---|---|---|
| `starter/` | The app as the Secrets & Vault lab left it | - |
| `solution/` | Adds `spring-boot-starter-restclient`, `TlsController` (`/tls`), `CallController` (`/call`) and four profile files: `application-tls.yaml`, `-mtls`, `-client`, `-client-cert`. Copy it into your `spring-ms` clone at the start of the lab | all |
| `openshift/admin/cert-manager-operator.yaml` | ADMIN: OperatorGroup and Subscription for the cert-manager Operator | setup |
| `openshift/cert-manager-ca-issuer.yaml` | Self-signed Issuer, root CA Certificate, CA Issuer `lab-ca` | 7 |
| `openshift/cert-manager-certificates.yaml` | Server Certificate for `hello-cm` (DNS names contain the project `jegan`) and a client Certificate | 7, 8 |
| `commands/` | Every command from the lab, one file per step, including the `openssl` commands that create your CA, server and client certificates | all |

The lab commands use `jegan`, the trainer's user name and OpenShift project. Replace `jegan` with your own Linux user name wherever it appears, in the `commands/` files and in the YAML files.

The certificates and keys are not in this folder on purpose. You create them with `openssl` in Steps 1 and 3, so every trainee has their own CA.

`solution/` here is the `starter/` of the Probes & Health Checks lab.

## Build it on OpenShift

Nobody pushes to `https://github.com/tektutor/spring-ms.git`, so OpenShift builds your local copy instead (Step 1 of the lab):

```
oc new-build --name=hello-microservice --binary=true \
    registry.access.redhat.com/ubi9/openjdk-21:latest
until oc get istag openjdk-21:latest >/dev/null 2>&1; do sleep 3; done
oc start-build hello-microservice --from-dir=. --follow
oc new-app --image-stream=hello-microservice:latest --name=hello-microservice
```

Run `oc start-build` in your own `spring-ms` clone to build your edits, or in this zip's `solution/` folder to build the finished code.

## Build and run the solution locally

You need JDK 21 and Maven 3.9.

```
cd solution
mvn -q package -DskipTests
java -jar target/spring-hello-1.0.jar
```

With no profile the app is plain HTTP: `curl localhost:8080/tls` returns `"secure":false`. The `tls` profile needs a certificate and key in `TLS_DIR` (default `/etc/tls/server`).
