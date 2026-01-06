# SpokeLua to Main Migration Checklist

Use this checklist when performing the migration to ensure all steps are completed.

## Pre-Migration Checklist

- [ ] Read `BRANCH_MIGRATION_GUIDE.md` completely
- [ ] Read `AUTOMATION_LIMITATIONS.md` to understand limitations
- [ ] Verify you have administrative access to the repository
- [ ] Notify all collaborators about the upcoming migration
- [ ] Document all active pull requests (they will be invalidated)
- [ ] Create a backup using:
  ```bash
  git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup
  ```
- [ ] Verify backup was created successfully
- [ ] Clone fresh copy of repository:
  ```bash
  git clone https://github.com/TLOBillyQ/Spoke.git
  cd Spoke
  ```

## Migration Execution Checklist

### Using Automated Script (Recommended)

- [ ] Make script executable (if not already):
  ```bash
  chmod +x migrate-spokelua-to-main.sh
  ```
- [ ] Run the migration script:
  ```bash
  ./migrate-spokelua-to-main.sh
  ```
- [ ] Confirm backup creation when prompted
- [ ] Type 'MIGRATE' to proceed with migration
- [ ] Wait for SpokeLua branch checkout
- [ ] Wait for orphan branch creation
- [ ] Wait for initial commit
- [ ] Type 'FORCE-PUSH' to confirm force push
- [ ] Wait for push to complete
- [ ] Verify success message

### Using Manual Process

If using manual steps instead, follow `BRANCH_MIGRATION_GUIDE.md`:

- [ ] Fetch all branches: `git fetch --all`
- [ ] Checkout SpokeLua: `git checkout SpokeLua`
- [ ] Create orphan branch: `git checkout --orphan new-main`
- [ ] Stage all files: `git add -A`
- [ ] Create initial commit with appropriate message
- [ ] Delete old main: `git branch -D main`
- [ ] Rename new branch: `git branch -m new-main main`
- [ ] Force push: `git push -f origin main`
- [ ] Set upstream: `git branch --set-upstream-to=origin/main main`

## Post-Migration Checklist

### GitHub Configuration

- [ ] Log into GitHub
- [ ] Navigate to repository settings:
  `https://github.com/TLOBillyQ/Spoke/settings/branches`
- [ ] Change default branch from old default to `main`
- [ ] Confirm the change
- [ ] (Optional) Add branch protection rules for `main`
- [ ] (Optional) Delete old branches if no longer needed

### Verification

- [ ] Check commit history:
  ```bash
  git log --oneline
  ```
- [ ] Verify only new commits appear
- [ ] Check remote status:
  ```bash
  git remote show origin
  ```
- [ ] Verify main branch is tracked
- [ ] Visit repository on GitHub web interface
- [ ] Verify files are all present
- [ ] Verify README displays correctly
- [ ] Check that default branch is now `main`

### Cleanup (Optional)

- [ ] Delete other branches locally:
  ```bash
  git branch -D <branch-name>
  ```
- [ ] Delete other branches on remote:
  ```bash
  git push origin --delete <branch-name>
  ```
- [ ] Keep backup for at least 30 days before deleting

## Communication Checklist

- [ ] Create announcement for collaborators
- [ ] Send notification to all team members
- [ ] Post in relevant communication channels
- [ ] Update project documentation
- [ ] Close or update relevant issues
- [ ] Add comment to affected pull requests

### Collaborator Instructions to Share

Share these instructions with all collaborators:

```
⚠️ IMPORTANT: Repository History Rewritten

The repository history has been rewritten. Please follow these steps:

1. Backup any local changes:
   git stash
   (or commit to a temporary branch)

2. Delete your local repository
   
3. Re-clone the repository:
   git clone https://github.com/TLOBillyQ/Spoke.git

4. If you had local changes, create a new branch and reapply them

5. Any open pull requests will need to be recreated

Thank you for your cooperation!
```

## Rollback Checklist (If Needed)

If something goes wrong and you need to rollback:

- [ ] Stop any in-progress operations
- [ ] Navigate to backup directory:
  ```bash
  cd /path/to/spoke-backup
  ```
- [ ] Restore from backup:
  ```bash
  git push --mirror https://github.com/TLOBillyQ/Spoke.git
  ```
- [ ] Verify restoration on GitHub
- [ ] Notify collaborators about rollback
- [ ] Investigate what went wrong
- [ ] Update migration plan if necessary

## Troubleshooting Checklist

If you encounter issues:

- [ ] Check git version: `git --version` (should be 2.x or higher)
- [ ] Verify network connectivity
- [ ] Verify GitHub authentication works
- [ ] Check for sufficient disk space
- [ ] Review error messages carefully
- [ ] Consult `BRANCH_MIGRATION_GUIDE.md` for guidance
- [ ] Check if backup is intact
- [ ] Consider asking for help before proceeding

## Final Verification (After 24 Hours)

- [ ] Verify collaborators can clone repository
- [ ] Verify CI/CD pipelines work (if applicable)
- [ ] Verify all expected files are present
- [ ] Check for any reported issues
- [ ] Verify repository metrics (stars, forks) are intact
- [ ] Archive or delete migration documentation if desired
- [ ] Keep backup for 30+ days
- [ ] Document lessons learned

## Sign-off

Migration completed by: ___________________________

Date: ___________________________

Time: ___________________________

Verified by: ___________________________

Date: ___________________________

Notes:
_________________________________________________________________
_________________________________________________________________
_________________________________________________________________
_________________________________________________________________

## Important Reminders

✅ **DO:**
- Create and verify backups
- Notify all collaborators
- Follow checklist in order
- Take your time
- Ask for help if unsure

❌ **DON'T:**
- Skip the backup step
- Rush through the process
- Ignore warning messages
- Delete backups immediately
- Proceed if you're uncertain

---

**Document Version**: 1.0  
**Last Updated**: 2026-01-06  
**Related Documents**: BRANCH_MIGRATION_GUIDE.md, AUTOMATION_LIMITATIONS.md, MIGRATION_README.md
