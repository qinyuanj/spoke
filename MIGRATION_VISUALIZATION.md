# Migration Process Visualization

## Current State → Desired State

```
BEFORE MIGRATION:
================

Repository: TLOBillyQ/Spoke
├── main (default) - Old history with many commits
│   └── commit A
│       └── commit B
│           └── commit C
│               └── ... (many commits)
│
├── SpokeLua - Branch with Lua integration
│   └── commit X
│       └── commit Y
│           └── commit Z
│               └── ... (many commits)
│
└── Other branches
    └── copilot/*, feature/*, etc.


AFTER MIGRATION:
===============

Repository: TLOBillyQ/Spoke
└── main (default) - Fresh history, SpokeLua content
    └── Initial commit: Spoke framework with Lua support
        └── (clean history starts here)

All other branches: DELETED
```

## Migration Process Flow

```
┌─────────────────────────────────────────────────────────────┐
│                     START MIGRATION                          │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 1: Create Backup                                       │
│  git clone --mirror https://github.com/TLOBillyQ/Spoke.git  │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 2: Fetch All Branches                                  │
│  git fetch --all                                             │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 3: Checkout SpokeLua Branch                           │
│  git checkout SpokeLua                                       │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 4: Create Orphan Branch (Fresh History)               │
│  git checkout --orphan new-main                              │
│  (No parent commits - clean slate)                           │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 5: Stage All Files                                     │
│  git add -A                                                  │
│  (All SpokeLua content staged)                               │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 6: Create Initial Commit                               │
│  git commit -m "Initial commit: Spoke framework with Lua"   │
│  (Single commit with all content)                            │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 7: Replace Old Main Branch                            │
│  git branch -D main                                          │
│  git branch -m new-main main                                 │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 8: Force Push to Remote                               │
│  git push -f origin main                                     │
│  ⚠️ POINT OF NO RETURN ⚠️                                   │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 9: Update Default Branch on GitHub                    │
│  (Manual step via web interface)                            │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 10: Clean Up Old Branches (Optional)                  │
│  git push origin --delete <branch-name>                      │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│  Step 11: Notify Collaborators                              │
│  (Manual communication step)                                 │
└───────────────────────┬─────────────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────────────┐
│                  MIGRATION COMPLETE                          │
└─────────────────────────────────────────────────────────────┘
```

## Git History Transformation

### Before (Multiple branches with long history)

```
main:
  * commit N (HEAD)
  * commit N-1
  * commit N-2
  * ...
  * commit 2
  * commit 1 (root)

SpokeLua:
  * commit M (HEAD)
  * commit M-1
  * commit M-2
  * ...
  * commit 2
  * commit 1 (root)
```

### After (Single branch with fresh history)

```
main:
  * Initial commit: Spoke framework with Lua support (HEAD)
    └── Contains all files from SpokeLua branch
    └── Clean history - no parent commits
```

## File System Comparison

### Before Migration

```
Spoke/
├── .git/
│   ├── refs/heads/main
│   ├── refs/heads/SpokeLua
│   ├── refs/heads/copilot/*
│   └── refs/remotes/origin/*
├── [main branch files]
└── [when on SpokeLua: SpokeLua files]
```

### After Migration

```
Spoke/
├── .git/
│   ├── refs/heads/main (only branch)
│   └── refs/remotes/origin/main
├── Assets/
│   ├── Game/
│   ├── ThirdParty/Plugins/Spoke/
│   └── ...
├── Packages/
├── ProjectSettings/
├── README.md
└── Spoke.slnx
```

## Risk and Safety Diagram

```
╔═══════════════════════════════════════════════════════════╗
║                     SAFETY ZONES                           ║
╚═══════════════════════════════════════════════════════════╝

┌────────────────────────────────────────────────────────────┐
│  GREEN ZONE: Reversible Actions                            │
│  ✓ Create backup                                           │
│  ✓ Fetch branches                                          │
│  ✓ Checkout branches                                       │
│  ✓ Create local branches                                   │
│  ✓ Local commits                                           │
└────────────────────────────────────────────────────────────┘
                        │
                        │ git push -f origin main
                        ▼
┌────────────────────────────────────────────────────────────┐
│  RED ZONE: Irreversible Without Backup                     │
│  ⚠ Force push to remote                                    │
│  ⚠ Delete remote branches                                  │
│  ⚠ Change default branch                                   │
│                                                             │
│  Can only recover with backup!                             │
└────────────────────────────────────────────────────────────┘
```

## Automated Script Flow

```
./migrate-spokelua-to-main.sh
│
├─► Display warnings
├─► Request backup confirmation ───► NO ──► EXIT
│                                │
│                               YES
│                                │
├─► Request migration confirmation ─► NOT "MIGRATE" ──► EXIT
│                                   │
│                                 "MIGRATE"
│                                   │
├─► Fetch all branches
├─► Checkout SpokeLua branch
├─► Create orphan branch
├─► Stage all files
├─► Create initial commit
├─► Delete old main branch
├─► Rename new branch to main
│
├─► Request force push confirmation ─► NOT "FORCE-PUSH" ──► EXIT
│                                     │
│                                "FORCE-PUSH"
│                                     │
├─► Force push to remote
├─► Set upstream tracking
└─► Display success message
    └─► Display next steps
```

## Decision Tree

```
Do you need to rewrite history?
│
├─YES─► Do you want to keep commit history?
│       │
│       ├─YES─► Use merge strategy (safer)
│       │       └─► git merge -X theirs SpokeLua
│       │
│       └─NO──► Do you want fresh start?
│               │
│               └─YES─► Use orphan branch method (this guide)
│                       └─► git checkout --orphan new-main
│
└─NO──► Just want to merge branches?
        └─► Use normal merge
            └─► git merge SpokeLua
```

## Timeline Estimate

```
Task                          │ Time Estimate
──────────────────────────────┼──────────────────
Read documentation            │ 15-20 minutes
Create backup                 │ 5-10 minutes
Run migration script          │ 2-5 minutes
Update GitHub settings        │ 2-3 minutes
Notify collaborators          │ 5-10 minutes
──────────────────────────────┼──────────────────
TOTAL                         │ ~30-45 minutes
```

---

## Legend

```
Symbol  │ Meaning
────────┼──────────────────────────
✓       │ Safe operation
⚠       │ Requires caution
✗       │ Destructive operation
─►      │ Process flow
└──     │ Tree structure
│       │ Connection/continuation
```

---

**Note**: This visualization helps understand the migration process.
For detailed instructions, refer to `BRANCH_MIGRATION_GUIDE.md`.
