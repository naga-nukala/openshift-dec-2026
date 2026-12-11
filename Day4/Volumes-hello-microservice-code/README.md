# Volumes for hello-microservice: source code

Companion code for `Lab-Volumes-hello-microservice.pdf` (Day 4 add-on lab).

| Path | What it is | Lab step |
|---|---|---|
| `solution/` | The app as the Probes lab left it: `/config` and `/secret`. This lab adds no code. Copy it into your `spring-ms` clone at the start of the lab | 0 |
| `openshift/hello-statefulset.yaml` | Headless Service and a two-pod StatefulSet `web` with one 1 GiB PVC per pod | 9 |
| `openshift/postgresql.yaml` | Headless Service and a PostgreSQL 16 StatefulSet with a 1 GiB PVC. Reads the Secret `postgresql` | 10 |
| `commands/` | Every command from the lab, one file per step | all |

The lab commands use `jegan`, the trainer's user name and OpenShift project. Replace `jegan` with your own Linux user name wherever it appears, in the `commands/` files and in the YAML files.

Both StatefulSets use the cluster's default StorageClass. Step 0 checks that one exists.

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

