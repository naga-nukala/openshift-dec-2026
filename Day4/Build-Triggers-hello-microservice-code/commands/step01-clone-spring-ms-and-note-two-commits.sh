# Build Triggers lab
# Commands for Step 1, copied from the lab handout.
# Paste them one block at a time: some wait for Ctrl+C, some are ADMIN only.

# Clone the course repository and list its latest commits. The default branch is master:
git clone https://github.com/tektutor/spring-ms.git && cd spring-ms
git log --oneline -3

# Record two commits: the tip of master, which every build uses unless told otherwise, and the commit before it, which Step 9 builds on purpose. Run the rest of the lab in this terminal, because the variables exist only in this shell.
FIRST_SHA=$(git rev-parse HEAD)
OLD_SHA=$(git rev-parse HEAD~1)
echo $FIRST_SHA $OLD_SHA
