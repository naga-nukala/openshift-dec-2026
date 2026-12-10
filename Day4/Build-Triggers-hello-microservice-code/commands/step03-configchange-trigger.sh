# Build Triggers lab
# Commands for Step 3, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Apply it and look at the builds straight away:
oc apply -f hello-bc.yaml
oc get builds
oc describe build hello-microservice-1 | grep 'Build trigger cause'

# Follow the log. The first S2I build downloads Maven dependencies and takes 2 to 4 minutes.
oc logs -f bc/hello-microservice

# Now change the BuildConfig and check whether a second build starts:
oc set env bc/hello-microservice MAVEN_ARGS_APPEND="-Dmaven.test.skip=true"
oc get builds
oc get bc hello-microservice -o jsonpath='{.status.lastVersion}{"\n"}'
