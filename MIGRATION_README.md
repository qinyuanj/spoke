# SpokeLua 分支迁移说明 / SpokeLua Branch Migration Instructions

[中文](#中文说明) | [English](#english-instructions)

---

## 中文说明

### 目标
将SpokeLua分支作为新的main分支，并重写所有commit history，使其看起来像一个全新的分支。

### 快速开始

#### 方法1：使用自动化脚本（推荐）

1. **创建备份**（重要！）
   ```bash
   git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup
   ```

2. **克隆仓库并运行脚本**
   ```bash
   git clone https://github.com/TLOBillyQ/Spoke.git
   cd Spoke
   ./migrate-spokelua-to-main.sh
   ```

3. **在GitHub上更新默认分支**
   - 访问：https://github.com/TLOBillyQ/Spoke/settings/branches
   - 设置 "main" 为默认分支

#### 方法2：手动操作

请查看 `BRANCH_MIGRATION_GUIDE.md` 获取详细步骤。

### 重要文档

- 📖 `BRANCH_MIGRATION_GUIDE.md` - 完整的迁移指南，包含多种方法
- 🚀 `migrate-spokelua-to-main.sh` - 自动化迁移脚本
- ⚠️ `AUTOMATION_LIMITATIONS.md` - 自动化限制说明

### ⚠️ 警告

此操作将：
- ✗ 删除所有现有的commit历史
- ✗ 强制推送到远程仓库
- ✗ 使所有现有的pull request失效
- ✗ 要求所有协作者重新克隆仓库

**请确保在执行前创建备份！**

### 为什么不能自动完成？

由于安全限制，自动化代理无法：
- 获取远程SpokeLua分支（认证失败）
- 执行force push操作
- 修改GitHub仓库设置

因此，必须由有管理员权限的人手动执行这些操作。

---

## English Instructions

### Objective
Make the SpokeLua branch the new main branch and rewrite all commit history to make it appear as a fresh new branch.

### Quick Start

#### Method 1: Use Automated Script (Recommended)

1. **Create a Backup** (Important!)
   ```bash
   git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup
   ```

2. **Clone Repository and Run Script**
   ```bash
   git clone https://github.com/TLOBillyQ/Spoke.git
   cd Spoke
   ./migrate-spokelua-to-main.sh
   ```

3. **Update Default Branch on GitHub**
   - Visit: https://github.com/TLOBillyQ/Spoke/settings/branches
   - Set "main" as the default branch

#### Method 2: Manual Process

Please refer to `BRANCH_MIGRATION_GUIDE.md` for detailed steps.

### Important Documentation

- 📖 `BRANCH_MIGRATION_GUIDE.md` - Complete migration guide with multiple approaches
- 🚀 `migrate-spokelua-to-main.sh` - Automated migration script
- ⚠️ `AUTOMATION_LIMITATIONS.md` - Explanation of automation limitations

### ⚠️ Warning

This operation will:
- ✗ Delete all existing commit history
- ✗ Force push to remote repository
- ✗ Invalidate all existing pull requests
- ✗ Require all collaborators to re-clone the repository

**Please ensure you create a backup before proceeding!**

### Why Can't This Be Automated?

Due to security restrictions, the automated agent cannot:
- Fetch the remote SpokeLua branch (authentication failure)
- Execute force push operations
- Modify GitHub repository settings

Therefore, these operations must be performed manually by someone with administrator access.

---

## Quick Reference

### If You Have Admin Access

```bash
# 1. Backup
git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup

# 2. Run migration
cd Spoke
./migrate-spokelua-to-main.sh

# 3. Update GitHub settings (manual)
# 4. Notify collaborators
```

### If Migration Goes Wrong

```bash
# Restore from backup
cd spoke-backup
git push --mirror https://github.com/TLOBillyQ/Spoke.git
```

---

## Contact

If you have questions or need assistance, please:
1. Read the detailed guide in `BRANCH_MIGRATION_GUIDE.md`
2. Check the limitations explained in `AUTOMATION_LIMITATIONS.md`
3. Open an issue if you encounter problems

---

**最后更新 / Last Updated**: 2026-01-06
