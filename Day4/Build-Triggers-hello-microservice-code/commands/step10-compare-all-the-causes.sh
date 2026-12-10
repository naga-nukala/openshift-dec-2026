# Build Triggers lab
# Commands for Step 10, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Step 10: Compare all the causes
oc get builds -l buildconfig=hello-microservice \
    -o custom-columns='NAME:.metadata.name,CAUSE:.spec.triggeredBy[0].message,COMMIT:.spec.revision.git.commit,STATUS:.status.phase'
