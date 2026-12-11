# Volumes lab
# Commands for Step 6, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# You asked for a claim, not a disk. The StorageClass's provisioner made the PV for it
oc get pvc hello-data -o jsonpath='{.spec.storageClassName} {.spec.volumeName}{"\n"}'
oc get storageclass $(oc get pvc hello-data -o jsonpath='{.spec.storageClassName}') \
    -o jsonpath='{.provisioner} {.reclaimPolicy} {.volumeBindingMode}{"\n"}'
oc get events --field-selector involvedObject.name=hello-data \
    -o custom-columns=REASON:.reason,MESSAGE:.message
