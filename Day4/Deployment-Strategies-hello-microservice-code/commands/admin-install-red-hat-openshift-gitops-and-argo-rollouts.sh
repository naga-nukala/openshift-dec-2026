# Deployment Strategies lab
# Commands for ADMIN: Install Red Hat OpenShift GitOps and Argo Rollouts, copied from the lab handout.
# Paste them one block at a time.

# The operator runs one Argo Rollouts controller in namespace argo-rollouts. It watches every project
oc login -u kubeadmin --insecure-skip-tls-verify=true https://api.ocp4.palmeto.org:6443
cd ~/openshift-dec-2026/Day4/Deployment-Strategies-hello-microservice-code/openshift
oc apply -f admin/openshift-gitops-operator.yaml
until oc -n openshift-gitops-operator get csv 2>/dev/null | grep -q Succeeded; do sleep 10; done
until oc get crd rolloutmanagers.argoproj.io >/dev/null 2>&1; do sleep 5; done
oc apply -f admin/rollout-manager.yaml
until oc -n argo-rollouts get deploy argo-rollouts >/dev/null 2>&1; do sleep 5; done
oc -n argo-rollouts rollout status deploy/argo-rollouts
oc apply -f admin/argo-rollouts-for-users.yaml
oc get crd rollouts.argoproj.io
