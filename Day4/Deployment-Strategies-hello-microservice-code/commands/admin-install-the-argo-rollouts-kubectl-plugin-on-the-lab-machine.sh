# Deployment Strategies lab
# Commands for ADMIN: Install the Argo Rollouts kubectl plugin on the lab machine, copied from the lab handout.
# Paste them one block at a time.

# oc finds the plugin by its file name, so it runs as "oc argo rollouts"
cd /tmp
curl -sLO https://github.com/argoproj/argo-rollouts/releases/latest/download/\
kubectl-argo-rollouts-linux-amd64
sudo install -m 0755 kubectl-argo-rollouts-linux-amd64 /usr/local/bin/kubectl-argo-rollouts
rm kubectl-argo-rollouts-linux-amd64
oc argo rollouts version
