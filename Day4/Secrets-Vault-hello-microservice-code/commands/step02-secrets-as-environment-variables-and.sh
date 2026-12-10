# Secrets and Vault lab
# Commands for Step 2, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# As environment variables. --prefix=DB_ gives DB_USERNAME and DB_PASSWORD, which Spring Boot reads as db.username and db.password
oc set env deploy/hello-microservice --from=secret/hello-db --prefix=DB_
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -c hello-microservice -- curl -s localhost:8080/secret; echo
oc exec deploy/hello-microservice -- env | grep ^DB_

# As mounted files. Remove the variables and mount the Secret at /etc/secrets/db. /etc/secrets/db/password becomes db.password
oc set env deploy/hello-microservice DB_USERNAME- DB_PASSWORD-
oc set volume deploy/hello-microservice --add --name=db --type=secret \
    --secret-name=hello-db --mount-path=/etc/secrets/db --default-mode=0440
oc rollout status deploy/hello-microservice
oc exec deploy/hello-microservice -c hello-microservice -- curl -s localhost:8080/secret; echo
oc exec deploy/hello-microservice -- ls -lL /etc/secrets/db
