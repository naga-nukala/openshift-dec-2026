# Secrets and External Vault for hello-microservice: source code

Companion code for `Lab-Secrets-Vault-hello-microservice.pdf` (Day 4 add-on lab, extends workbook Lab 4.1).

| Path | What it is | Lab step |
|---|---|---|
| `starter/` | The app as the ConfigMaps lab left it (Spring Boot 4.0.10, `/config`, Actuator on 8081) | 1 |
| `solution/` | After Step 1: adds Spring Cloud Vault (off by default), `DbProperties`, `SecretController` (`/secret`) and the `configtree:/etc/secrets/` import. Steps 2 to 11 use this code unchanged | 1-11 |
| `openshift/hello-api-key.yaml` | Immutable Opaque Secret written with `stringData` | 2 |
| `openshift/vault/hello-read-policy.hcl` | Vault policy that reads `secret/data/jegan/hello` only | 5 |
| `openshift/admin/external-secrets-operator.yaml` | ADMIN: OperatorGroup and Subscription for the Red Hat ESO | 6 |
| `openshift/admin/externalsecretsconfig.yaml` | ADMIN: deploys ESO and opens egress to Vault on 8200 | 6 |
| `openshift/eso-secretstore.yaml`, `eso-externalsecret.yaml` | SecretStore and ExternalSecret | 6 |
| `openshift/admin/vault-secrets-operator.yaml` | ADMIN: Subscription for the Vault Secrets Operator | 7 |
| `openshift/vso-connection-auth.yaml`, `vso-vaultstaticsecret.yaml` | VaultConnection, VaultAuth, VaultStaticSecret | 7 |
| `openshift/hello-agent-patch.yaml` | Vault Agent Injector annotations for `hello-agent` | 8 |
| `commands/` | Every command from the lab, one file per step, including the Helm install of Vault | all |

The lab commands use `jegan`, the trainer's user name and OpenShift project. Replace `jegan` with your own Linux user name wherever it appears, in the `commands/` files and in the YAML files.

The Vault role `jegan-hello`, the policy `jegan-hello-read` and the path `secret/jegan/hello` all carry the user name too.

Step 9 (Spring Cloud Vault) needs no extra file: it is switched on with environment variables, listed in `commands/step09-*.sh`.

`solution/` here is the `starter/` of the Certificates/TLS lab.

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

Then `DB_USERNAME=hello_app DB_PASSWORD=Passw0rd-v1 java -jar target/spring-hello-1.0.jar` and `curl localhost:8080/secret` shows fingerprint `0ceca767`.
