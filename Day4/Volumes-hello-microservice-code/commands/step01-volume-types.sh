# Volumes lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# A volume is a directory a pod can mount. Its type says where the data comes from. List the types this cluster knows
oc explain pod.spec.volumes | grep -E '^  [a-zA-Z]+[[:space:]]+<'
