#!/bin/bash

# Script to migrate SpokeLua branch to main with fresh history
# 将SpokeLua分支作为新的main分支，并重写所有commit history
#
# WARNING: This script rewrites git history and is DESTRUCTIVE
# Make sure you have a backup before running this script
#
# Usage: ./migrate-spokelua-to-main.sh
#

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${YELLOW}================================================${NC}"
echo -e "${YELLOW}SpokeLua to Main Branch Migration Script${NC}"
echo -e "${YELLOW}================================================${NC}"
echo ""

# Confirmation
echo -e "${RED}WARNING: This operation will:${NC}"
echo -e "${RED}  1. Rewrite git history${NC}"
echo -e "${RED}  2. Force push to remote${NC}"
echo -e "${RED}  3. Make recovery difficult without backups${NC}"
echo ""
read -p "Have you created a backup? (yes/no): " backup_confirm
if [ "$backup_confirm" != "yes" ]; then
    echo -e "${RED}Please create a backup first!${NC}"
    exit 1
fi

read -p "Type 'MIGRATE' to continue: " confirm
if [ "$confirm" != "MIGRATE" ]; then
    echo -e "${RED}Migration cancelled.${NC}"
    exit 1
fi

echo ""
echo -e "${GREEN}Step 1: Fetching all branches...${NC}"
git fetch --all

echo ""
echo -e "${GREEN}Step 2: Checking out SpokeLua branch...${NC}"
if ! git checkout SpokeLua; then
    echo -e "${RED}Error: SpokeLua branch not found!${NC}"
    echo "Available branches:"
    git branch -a
    exit 1
fi

echo ""
echo -e "${GREEN}Step 3: Creating new orphan branch...${NC}"
git checkout --orphan new-main

echo ""
echo -e "${GREEN}Step 4: Staging all files...${NC}"
git add -A

echo ""
echo -e "${GREEN}Step 5: Creating initial commit...${NC}"
git commit -m "Initial commit: Spoke framework with Lua support

This commit contains the complete Spoke framework including:
- Core reactive framework
- Lua integration
- Examples and documentation
- Game implementation (Slots and Daggers)

Migrated from SpokeLua branch on $(date +%Y-%m-%d)"

echo ""
echo -e "${GREEN}Step 6: Removing old main branch...${NC}"
# Verify we're on new-main before deleting main
current_branch=$(git branch --show-current)
if [ "$current_branch" != "new-main" ]; then
    echo -e "${RED}Error: Not on new-main branch. Current branch: $current_branch${NC}"
    exit 1
fi

if git show-ref --verify --quiet refs/heads/main; then
    git branch -D main
    echo "Old main branch deleted"
else
    echo "No existing main branch found"
fi

echo ""
echo -e "${GREEN}Step 7: Renaming new-main to main...${NC}"
git branch -m new-main main

echo ""
echo -e "${YELLOW}Step 8: Ready to force push to remote${NC}"
echo -e "${RED}This is the point of no return!${NC}"
read -p "Type 'FORCE-PUSH' to continue: " push_confirm
if [ "$push_confirm" != "FORCE-PUSH" ]; then
    echo -e "${RED}Push cancelled. Your local changes remain.${NC}"
    echo "To reset: git checkout SpokeLua && git branch -D main"
    exit 1
fi

echo ""
echo -e "${GREEN}Pushing to remote...${NC}"
git push -f origin main

echo ""
echo -e "${GREEN}Step 9: Setting upstream tracking...${NC}"
git branch --set-upstream-to=origin/main main

echo ""
echo -e "${GREEN}================================================${NC}"
echo -e "${GREEN}Migration Complete!${NC}"
echo -e "${GREEN}================================================${NC}"
echo ""
echo -e "${YELLOW}Next steps:${NC}"
echo "1. Update default branch on GitHub:"
echo "   - Go to repository Settings → Branches"
echo "   - Set 'main' as default branch"
echo ""
echo "2. (Optional) Delete old branches:"
echo "   git push origin --delete SpokeLua"
echo "   git push origin --delete <other-branch-names>"
echo ""
echo "3. Notify all collaborators to re-clone the repository"
echo ""
echo -e "${YELLOW}Verification:${NC}"
echo "Check commit history: git log --oneline"
echo "Check remote status: git remote show origin"
echo ""
