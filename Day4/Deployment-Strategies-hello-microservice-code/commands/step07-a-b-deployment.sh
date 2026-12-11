# Deployment Strategies lab
# Commands for Step 7, copied from the lab handout.
# Paste them one block at a time.

# Two versions live at the same time, and each user stays on one of them, so you can compare how the groups behave. The router sets a cookie that pins a user to the pod that served them. Name the cookie ab_group and split 50/50
oc set route-backends hello hello-blue=50 hello-green=50
oc annotate route hello router.openshift.io/cookie_name=ab_group
sleep 5
for user in alice bob carol dave; do
    for i in 1 2 3; do
        echo -n "$user "
        curl -s -b $user.txt -c $user.txt http://hello-jegan.apps.ocp4.palmeto.org/version
    done
done
grep -o 'ab_group.*' alice.txt

# Give testers their own URL straight to version B
oc expose svc/hello-green --name=hello-beta
curl -s http://hello-beta-jegan.apps.ocp4.palmeto.org/version
