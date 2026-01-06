# SpokeLua Branch Migration Guide

## Objective
将SpokeLua分支作为新的main分支，然后仅保留主分支，之后重写所有commit history，好像是一个新分支一样

(Make the SpokeLua branch the new main branch, keep only the main branch, and rewrite all commit history as if it's a new branch)

## Prerequisites
- Administrative access to the TLOBillyQ/Spoke repository
- Git command line tools installed
- Backup of the repository (recommended)

## Steps to Execute

### Step 1: Backup Current Repository
```bash
# Clone the repository with all branches
git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup
```

### Step 2: Fetch All Branches
```bash
# Navigate to your local repository
cd /path/to/Spoke

# Fetch all branches from remote
git fetch --all

# List all branches to verify SpokeLua exists
git branch -a
```

### Step 3: Create a Fresh Branch from SpokeLua
```bash
# Checkout the SpokeLua branch
git checkout SpokeLua

# Create a new orphan branch (this starts fresh history)
git checkout --orphan new-main

# Stage all current files
git add -A

# Make the initial commit
git commit -m "Initial commit: Spoke framework with Lua support"
```

### Step 4: Replace Main Branch
```bash
# Delete the old main branch locally
git branch -D main

# Rename the new branch to main
git branch -m new-main main
```

### Step 5: Force Push to Remote (⚠️ Destructive Operation)
```bash
# Push the new main branch (this will rewrite history on remote)
git push -f origin main

# Set upstream tracking
git branch --set-upstream-to=origin/main main
```

### Step 6: Clean Up Other Branches (Optional)
```bash
# List all remote branches
git branch -r

# Delete other branches from remote (if you want only main)
# Be very careful with this step
git push origin --delete <branch-name>

# Or delete all branches except main
for branch in $(git branch -r | grep -v 'main$'); do
  branch_name=${branch#origin/}
  git push origin --delete "$branch_name"
done
```

### Step 7: Update Default Branch on GitHub
1. Go to https://github.com/TLOBillyQ/Spoke/settings
2. Navigate to "Branches" section
3. Set "main" as the default branch
4. Click "Update"

### Step 8: Protect the Main Branch (Recommended)
1. In repository settings → Branches
2. Add branch protection rule for "main"
3. Configure required protections as needed

### Step 9: Notify Collaborators
Inform all collaborators that:
- The repository history has been rewritten
- They should delete their local clones and re-clone
- All open pull requests may need to be recreated

## Alternative Approach: Squash All History

If you want to keep the SpokeLua content but with a completely fresh single commit:

```bash
# Checkout SpokeLua branch
git checkout SpokeLua

# Create a new orphan branch
git checkout --orphan new-main

# Stage everything
git add -A

# Create a single commit with all changes
git commit -m "Initial commit: Complete Spoke framework

This commit contains the full Spoke framework with Lua support,
including all features and examples from the SpokeLua branch."

# Replace main
git branch -D main
git branch -m new-main main

# Force push
git push -f origin main
```

## Verification Steps

After migration, verify:

```bash
# Check commit history
git log --oneline

# Should show fresh commit history starting from your initial commit

# Verify all files are present
ls -la

# Check remote tracking
git remote -v
git branch -vv
```

## Rollback Plan

If something goes wrong:

```bash
# Restore from backup mirror
cd /path/to/spoke-backup
git push --mirror https://github.com/TLOBillyQ/Spoke.git
```

## Important Warnings

⚠️ **This operation is destructive and irreversible without backups**

- All commit history will be lost
- All pull requests will be invalidated
- All collaborators must re-clone
- GitHub stars, watchers, and forks will remain but point to old history
- Issues and discussions will remain but commit references may break

## Environment Constraints

This guide is provided because the automated agent cannot:
- Fetch branches due to authentication restrictions
- Force push to rewrite history (security restriction)
- Use `git rebase` or `git reset` with force push
- Access other branches that weren't cloned initially

Therefore, these operations must be performed manually by someone with repository administrative access.

## Recommended Alternative: Merge Strategy

If preserving history is important, consider this safer approach:

```bash
# Checkout main
git checkout main

# Merge SpokeLua with strategy that takes all their changes
git merge -X theirs SpokeLua -m "Merge SpokeLua into main"

# Push normally (no force needed)
git push origin main

# Delete SpokeLua branch if desired
git push origin --delete SpokeLua
```

This keeps history but makes SpokeLua content the new state of main.
