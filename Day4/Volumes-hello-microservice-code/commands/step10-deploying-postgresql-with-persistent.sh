# Volumes lab
# Commands for Step 10, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# The image reads its user, password and database from the Secret postgresql. Create the Secret first, then the StatefulSet
oc create secret generic postgresql --from-literal=POSTGRESQL_USER=hello \
    --from-literal=POSTGRESQL_PASSWORD=Passw0rd-v1 --from-literal=POSTGRESQL_DATABASE=hello
cd ~/openshift-dec-2026/Day4/Volumes-hello-microservice-code/openshift
oc apply -f postgresql.yaml
oc rollout status statefulset/postgresql --timeout=5m
oc get pvc data-postgresql-0

# Add a row, delete the pod, read the row back
oc exec postgresql-0 -- psql -d hello -c "CREATE TABLE notes (text varchar(80));"
oc exec postgresql-0 -- psql -d hello -c "INSERT INTO notes VALUES ('saved before the delete');"
oc delete pod postgresql-0 --wait
oc wait --for=condition=Ready pod/postgresql-0 --timeout=180s
oc exec postgresql-0 -- psql -d hello -c "SELECT * FROM notes;"
