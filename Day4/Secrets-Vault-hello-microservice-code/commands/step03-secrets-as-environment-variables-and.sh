# Secrets and Vault lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# As environment variables. --prefix=DB_ turns the keys into DB_USERNAME and DB_PASSWORD, which Spring Boot's relaxed binding maps to db.username and db.password:
oc set env deploy/hello-microservice --from=secret/hello-db --prefix=DB_
oc rollout status deploy/hello-microservice
show hello-microservice
oc set env deploy/hello-microservice --list
oc exec deploy/hello-microservice -- env | grep ^DB_

# Remove the variables and mount the Secret as files instead, at /etc/secrets/db. The config tree import from Step 1 turns /etc/secrets/db/password into db.password. --default-mode=0440 keeps the files away from other users but readable by the pod's group, which OpenShift sets to the project's fsGroup:
oc rollout pause deploy/hello-microservice
oc set env deploy/hello-microservice DB_USERNAME- DB_PASSWORD-
oc set volume deploy/hello-microservice --add --name=db --type=secret \
    --secret-name=hello-db --mount-path=/etc/secrets/db --default-mode=0440
oc rollout resume deploy/hello-microservice
oc rollout status deploy/hello-microservice
show hello-microservice
oc exec deploy/hello-microservice -- ls -lL /etc/secrets/db
oc exec deploy/hello-microservice -- id
