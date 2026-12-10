# Probes and Health Checks for hello-microservice: source code

Companion code for `Lab-Probes-Health-Checks-hello-microservice.pdf` (Day 4 add-on lab).

| Path | What it is | Lab step |
|---|---|---|
| `starter/` | The app as the earlier add-on labs left it (ConfigMaps, Secrets & Vault, Certificates/TLS) | - |
| `solution/` | Adds `DownstreamHealthIndicator`, `WarmUp` (`HELLO_STARTUP_DELAY`), `ProbeController` (`/probe`), `SlowController` (`/slow`), and the health groups and graceful shutdown settings in `application.yaml`. Copy it into your `spring-ms` clone at the start of the lab | all |
| `openshift/reference/probe-types-example.yaml` | HTTP, TCP and exec probes written as YAML, for reference | 4 |
| `commands/` | Every command from the lab, one file per step. The probes themselves are added with `oc set probe` | all |

The lab commands use `jegan`, the trainer's user name and OpenShift project. Replace `jegan` with your own Linux user name wherever it appears, in the `commands/` files and in the YAML files.

If you skipped the Secrets and TLS labs, this `solution/` still works: their code stays switched off unless you set their profiles or variables.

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

Then `curl localhost:8081/actuator/health/readiness` and `curl -X POST localhost:8080/probe/downstream/down` show the probe switches.
