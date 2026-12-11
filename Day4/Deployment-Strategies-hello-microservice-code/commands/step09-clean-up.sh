# Deployment Strategies lab
# Commands for Clean up, copied from the lab handout.
# Paste them one block at a time.

rm -f rolling.log recreate.log alice.txt bob.txt carol.txt dave.txt
oc delete project jegan
while oc get project jegan >/dev/null 2>&1; do sleep 5; done
