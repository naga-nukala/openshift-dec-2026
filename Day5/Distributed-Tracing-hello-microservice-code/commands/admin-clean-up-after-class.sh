# Distributed Tracing lab
# Commands for ADMIN section, copied from the lab handout.
# Paste them one block at a time.

oc delete -f admin/tracing-uiplugin.yaml -f admin/tracing-for-trainees.yaml
oc delete -f admin/otel-central-collector.yaml
oc delete -f admin/tempo.yaml
