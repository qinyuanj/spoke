# Instructions to Rewrite Repository History

## Goal
Make the SpokeLua branch the new main branch with a clean commit history, as if it were a new repository.

## Current Status
This PR demonstrates how to create a clean history. The actual history rewrite requires force-push privileges which are available to repository owners/administrators.

## Steps to Complete the History Rewrite

### Option 1: Using Git Commands (Recommended)

As a repository owner with force-push privileges, execute these commands:

```bash
# Clone the repository
git clone https://github.com/TLOBillyQ/Spoke.git
cd Spoke

# Checkout the branch with SpokeLua content (if not already on it)
# The current branch copilot/set-spokelua-as-main-again has all the content
git checkout copilot/set-spokelua-as-main-again

# Create a new orphan branch with clean history
git checkout --orphan new-main

# Stage all files
git add -A

# Create the initial commit
git commit -m "Initial commit: Spoke framework with Lua integration"

# Delete the old main branch (if it exists)
git branch -D main 2>/dev/null || true

# Rename the new branch to main
git branch -m new-main main

# Force push to update the remote main branch
git push -f origin main

# Update the default branch in GitHub settings to 'main' if needed

# Clean up old branches (optional)
# git push origin --delete <branch-name>  # for each branch you want to remove
```

### Option 2: Using GitHub UI

1. **Create the clean history branch**:
   - Merge this PR `copilot/set-spokelua-as-main-again` 
   - Or use the branch as-is

2. **Set as default branch**:
   - Go to Repository Settings → Branches
   - Change the default branch to `copilot/set-spokelua-as-main-again` or `main`
   - Confirm the change

3. **Create new main from this branch** (if you want to keep the name 'main'):
   - After setting default, create a new branch called `main` from `copilot/set-spokelua-as-main-again`
   - Make it the default branch
   - Delete the old `copilot/set-spokelua-as-main-again` branch

4. **Optional - Rewrite history**:
   - Follow Option 1 commands with force-push to clean up the history
   - This will require admin/owner privileges

### Option 3: Create a Fresh Repository

If you want a completely fresh start:

1. Create a new repository on GitHub
2. Clone this branch locally: `git clone -b copilot/set-spokelua-as-main-again https://github.com/TLOBillyQ/Spoke.git spoke-new`
3. Follow the orphan branch steps from Option 1 to create clean history
4. Push to the new repository

## What This PR Contains

- All SpokeLua framework content
- Clean directory structure with:
  - `Assets/ThirdParty/Plugins/Spoke/` - Framework code
  - `Assets/Game/` - Example game implementation
  - Unity project files
  - Documentation

## Verification

After completing the history rewrite, verify:

```bash
# Check that history is clean
git log --oneline

# Should show only commits from the new clean history

# Check that all files are present
ls -la Assets/ThirdParty/Plugins/Spoke/

# Should show all framework files
```

## Notes

- **Backup**: Before rewriting history, consider backing up the current repository
- **Collaborators**: Inform any collaborators about the history rewrite
- **Force Push**: Required to rewrite remote history - only repository owners have this privilege
- **Protected Branches**: Remove branch protection rules temporarily if main is protected
