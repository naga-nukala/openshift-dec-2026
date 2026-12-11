# Volumes lab
# Commands for Step 4, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# A PV is a piece of real storage: a disk, an NFS share, a Ceph volume. PVs belong to the cluster, not to a project, so trainees cannot list them
oc auth can-i list persistentvolumes

# ADMIN - the trainer shows the PVs of the cluster
oc get pv -o custom-columns=NAME:.metadata.name,SIZE:.spec.capacity.storage,\
MODES:.spec.accessModes,RECLAIM:.spec.persistentVolumeReclaimPolicy,\
STATUS:.status.phase,CLAIM:.spec.claimRef.name,CLASS:.spec.storageClassName
