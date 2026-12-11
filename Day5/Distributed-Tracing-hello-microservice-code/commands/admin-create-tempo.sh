# Distributed Tracing lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

cat admin/tempo.yaml
oc apply -f admin/tempo.yaml
oc -n tracing-system wait --for=condition=Ready tempomonolithic/classroom --timeout=600s
oc -n tracing-system get tempomonolithic,pods,pvc
oc -n tracing-system get svc tempo-classroom-gateway
