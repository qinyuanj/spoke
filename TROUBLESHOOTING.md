# Migration Troubleshooting Guide / 迁移故障排除指南

Quick solutions to common problems during SpokeLua branch migration.

## Table of Contents
- [Before Migration Issues](#before-migration-issues)
- [During Migration Issues](#during-migration-issues)
- [After Migration Issues](#after-migration-issues)
- [Recovery Procedures](#recovery-procedures)

---

## Before Migration Issues

### Issue: Cannot find SpokeLua branch

**Symptoms:**
```
error: pathspec 'SpokeLua' did not match any file(s) known to git
```

**Solutions:**
1. List all available branches:
   ```bash
   git branch -a
   ```

2. Fetch all branches from remote:
   ```bash
   git fetch --all
   ```

3. Check if branch has different name:
   ```bash
   git branch -a | grep -i lua
   git branch -a | grep -i spoke
   ```

4. If branch doesn't exist, you need to:
   - Verify the correct branch name
   - Check if you're in the correct repository
   - Contact repository owner

### Issue: Authentication failed during fetch

**Symptoms:**
```
fatal: Authentication failed for 'https://github.com/...'
```

**Solutions:**
1. Check your GitHub authentication:
   ```bash
   gh auth status
   ```

2. Re-authenticate:
   ```bash
   gh auth login
   ```

3. Or use SSH instead:
   ```bash
   git remote set-url origin git@github.com:TLOBillyQ/Spoke.git
   ```

4. Verify credentials are correct

### Issue: Insufficient permissions

**Symptoms:**
```
ERROR: Permission to TLOBillyQ/Spoke.git denied
```

**Solutions:**
1. Verify you have admin access to the repository
2. Check GitHub settings → Collaborators
3. Contact repository owner to grant access
4. Ensure you're using correct GitHub account

### Issue: Backup creation fails

**Symptoms:**
```
fatal: destination path 'spoke-backup' already exists
```

**Solutions:**
1. Remove existing backup (if safe):
   ```bash
   rm -rf spoke-backup
   ```

2. Or use different backup name:
   ```bash
   git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup-$(date +%Y%m%d)
   ```

3. Or move existing backup:
   ```bash
   mv spoke-backup spoke-backup-old
   ```

---

## During Migration Issues

### Issue: Script fails with "command not found"

**Symptoms:**
```
./migrate-spokelua-to-main.sh: line X: command not found
```

**Solutions:**
1. Check if script is executable:
   ```bash
   chmod +x migrate-spokelua-to-main.sh
   ```

2. Verify git is installed:
   ```bash
   git --version
   ```

3. Run with bash explicitly:
   ```bash
   bash migrate-spokelua-to-main.sh
   ```

### Issue: Cannot checkout SpokeLua branch

**Symptoms:**
```
error: Your local changes to the following files would be overwritten
```

**Solutions:**
1. Save local changes:
   ```bash
   git stash
   ```

2. Or commit changes:
   ```bash
   git add .
   git commit -m "Temp commit before migration"
   ```

3. Or discard changes (careful!):
   ```bash
   git reset --hard
   ```

### Issue: Failed to create orphan branch

**Symptoms:**
```
fatal: A branch named 'new-main' already exists
```

**Solutions:**
1. Delete existing branch:
   ```bash
   git branch -D new-main
   ```

2. Or use different temporary name:
   ```bash
   git checkout --orphan fresh-main
   ```

### Issue: Force push rejected

**Symptoms:**
```
error: failed to push some refs
! [remote rejected] main -> main (protected branch hook declined)
```

**Solutions:**
1. Check branch protection rules on GitHub:
   - Go to Settings → Branches
   - Temporarily disable protection for `main` branch

2. Verify you have admin rights

3. Check if branch is locked by another process

4. Try again after a moment:
   ```bash
   git push -f origin main
   ```

### Issue: Script hangs or freezes

**Symptoms:**
- Script stops responding
- No output for long time

**Solutions:**
1. Check network connection

2. Press Ctrl+C to cancel

3. Check git status:
   ```bash
   git status
   ```

4. Look for processes:
   ```bash
   ps aux | grep git
   ```

5. Kill hung processes if needed:
   ```bash
   kill <PID>
   ```

---

## After Migration Issues

### Issue: Files are missing after migration

**Symptoms:**
- Some files don't appear in the new main branch

**Solutions:**
1. Verify you checked out SpokeLua before creating orphan:
   ```bash
   git checkout SpokeLua
   ls -la  # Verify files are there
   ```

2. Check if files were in .gitignore:
   ```bash
   cat .gitignore
   ```

3. If files missing, restore from backup and retry

### Issue: Can't change default branch on GitHub

**Symptoms:**
- Option is grayed out
- "Update" button doesn't work

**Solutions:**
1. Verify branch exists on remote:
   ```bash
   git ls-remote --heads origin
   ```

2. Refresh GitHub page

3. Ensure you have admin rights

4. Check if there are branch protection conflicts

5. Try different browser or clear cache

### Issue: Collaborators can't clone

**Symptoms:**
```
fatal: couldn't find remote ref main
```

**Solutions:**
1. Verify main branch is pushed:
   ```bash
   git push origin main
   ```

2. Check default branch is set on GitHub

3. Have collaborators:
   ```bash
   git fetch --all
   git branch -r
   ```

4. Wait a few minutes for GitHub to update

### Issue: CI/CD pipelines failing

**Symptoms:**
- Build failures after migration
- "commit not found" errors

**Solutions:**
1. Update CI/CD configuration files

2. Reconfigure branch triggers

3. Clear CI/CD caches

4. Re-run failed builds

5. Check if pipelines reference old commit SHAs

### Issue: Pull requests show "nothing to merge"

**Symptoms:**
- Old PRs are empty or show no changes

**Solutions:**
This is expected behavior because:
- Old PRs reference old commit history
- That history no longer exists

Actions:
1. Close old pull requests with explanation
2. Have authors recreate PRs from fresh branches
3. Document which PRs need recreation

---

## Recovery Procedures

### Full Recovery: Restore Everything

If migration failed completely:

```bash
# Navigate to backup
cd /path/to/spoke-backup

# Push backup to remote (restores everything)
git push --mirror https://github.com/TLOBillyQ/Spoke.git
```

### Partial Recovery: Fix Specific Issues

If some parts succeeded but others failed:

```bash
# Check what exists
git branch -a
git log --oneline

# Restore specific branch from backup
cd spoke-backup
git push origin old-main:main  # Restore old main

# Or restore all branches except problematic ones
git push origin --all
```

### Recovery from Local Backup

If you only have local backup:

```bash
# Add backup as remote
git remote add backup /path/to/spoke-backup

# Fetch from backup
git fetch backup

# Restore branch
git checkout -b main backup/main
git push -f origin main
```

---

## Common Error Messages

### Error: "fatal: refusing to merge unrelated histories"

**Solution:**
```bash
git merge --allow-unrelated-histories <branch>
```

### Error: "Updates were rejected because the tip of your current branch is behind"

**Solution:**
```bash
git push -f origin main  # Force push is needed for migration
```

### Error: "fatal: Not a valid object name"

**Solution:**
- Commit SHA no longer exists (expected after rewrite)
- Use branch names instead of SHAs

### Error: "remote: Permission to repository denied"

**Solution:**
- Verify admin access
- Check GitHub token permissions
- Re-authenticate with `gh auth login`

---

## Emergency Contacts

If you're stuck and need help:

1. **Check existing documentation:**
   - BRANCH_MIGRATION_GUIDE.md
   - MIGRATION_FAQ.md
   - AUTOMATION_LIMITATIONS.md

2. **Verify backup exists:**
   ```bash
   ls -la spoke-backup
   ```

3. **Document the error:**
   - Take screenshots
   - Save error messages
   - Note what steps were completed

4. **Don't make it worse:**
   - Don't try random fixes
   - Don't delete anything
   - Don't force more pushes

5. **Get help:**
   - Open GitHub issue
   - Contact repository administrator
   - Share error messages and steps taken

---

## Prevention Tips

To avoid issues in future migrations:

1. ✅ Always create backups first
2. ✅ Read documentation completely before starting
3. ✅ Test on a clone first if possible
4. ✅ Do migration during low-traffic periods
5. ✅ Notify all collaborators in advance
6. ✅ Temporarily disable CI/CD during migration
7. ✅ Have admin access ready
8. ✅ Keep backup for 30+ days after migration
9. ✅ Document any custom steps for your situation
10. ✅ Verify each step completes before continuing

---

## Debug Mode

To run migration with detailed output:

```bash
# Add debug flag
set -x
./migrate-spokelua-to-main.sh

# Or run commands manually with verbose output
git fetch -v --all
git push -v -f origin main
```

---

## Health Check After Migration

Run these commands to verify everything is OK:

```bash
# 1. Check branch
git branch -vv

# 2. Check history
git log --oneline

# 3. Check remote
git remote show origin

# 4. Check files
ls -la

# 5. Check status
git status

# 6. Test clone in temp directory
cd /tmp
git clone https://github.com/TLOBillyQ/Spoke.git test-clone
cd test-clone
ls -la
git log --oneline
```

All should show:
- ✓ Only main branch exists
- ✓ Fresh commit history
- ✓ All files present
- ✓ Clean working directory
- ✓ Successful clone

---

## Still Having Issues?

If this guide didn't solve your problem:

1. Re-read the error message carefully
2. Search for exact error message online
3. Check if it's a temporary GitHub issue
4. Verify your network connection
5. Try again after a few minutes
6. Restore from backup if needed
7. Open issue with detailed information

**Remember:** If you have a backup, you can always recover!

---

**Last Updated:** 2026-01-06
