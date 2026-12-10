# Build Triggers for hello-microservice: source code

Companion code for `Lab-Build-Triggers-hello-microservice.pdf` (Day 3 add-on lab).

| Path | What it is | Lab step |
|---|---|---|
| `app/` | spring-ms as in https://github.com/tektutor/spring-ms.git (commit d7e1053). The BuildConfig clones this repository itself; this copy is for reading only | 1 |
| `openshift/triggers-imagestreams.yaml` | The `openjdk-21` builder and `hello-microservice` image streams | 2 |
| `openshift/hello-bc.yaml` | The BuildConfig with only the ConfigChange trigger, building `https://github.com/tektutor/spring-ms.git` branch `master` | 3 |
| `openshift/hello-bc-final.yaml` | The same BuildConfig with all four triggers, as in "The finished BuildConfig" | 10 |
| `openshift/webhook-access.yaml` | RoleBinding that lets anonymous webhook calls into your project | 7 |
| `payloads/github-push.json` | The push event body you send with curl. Uses `$NEW_SHA` | 8b |
| `payloads/generic-rollback.json` | The generic webhook body that builds the previous commit. Uses `$OLD_SHA` | 9 |
| `commands/` | Every command from the lab, one file per step | all |

The lab commands use `jegan`, the trainer's user name and OpenShift project. Replace `jegan` with your own Linux user name wherever it appears, in the `commands/` files and in the YAML files.

This lab changes no code, and trainees never push to GitHub. A real GitHub delivery is a trainer demo (Step 8a), because only the repository owner can add a webhook. Trainees send the same push event with curl (Step 8b). The JSON payloads come from heredocs in the lab, where your shell fills in the variables; paste the heredoc from `commands/` rather than sending these files as they are.
