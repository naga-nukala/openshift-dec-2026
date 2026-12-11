# Distributed Tracing lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc apply -f admin/otel-central-collector.yaml
oc -n tracing-system rollout status deploy/classroom-collector --timeout=300s
oc -n tracing-system get otelcol
oc -n tracing-system get svc | grep classroom
oc -n tracing-system logs deploy/classroom-collector | grep -i -E 'error|ready'
