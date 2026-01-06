# SpokeLua Migration FAQ / 常见问题解答

[English](#english-faq) | [中文](#中文常见问题)

---

## English FAQ

### General Questions

#### Q1: Why can't this be automated completely?

**A:** Due to security restrictions, automated agents cannot:
- Fetch branches from remote (authentication issues)
- Execute `git push --force` (security policy)
- Modify GitHub repository settings (requires web authentication)
- Delete branches on remote (requires admin access)

These operations must be performed manually by someone with repository administrator access.

#### Q2: What exactly does this migration do?

**A:** The migration:
1. Takes the content from the SpokeLua branch
2. Creates a completely new commit history starting fresh
3. Replaces the main branch with this new history
4. Optionally deletes all other branches
5. Makes it appear as if the repository just started with SpokeLua content

#### Q3: Will I lose any data?

**A:** If you follow the backup procedure, no data will be lost permanently. However:
- All commit history will be rewritten (old history removed)
- All pull requests will be invalidated
- All collaborators will need to re-clone
- Commit references in issues will break

The backup allows you to restore everything if needed.

#### Q4: How long does the migration take?

**A:** Typically:
- Reading documentation: 15-20 minutes
- Creating backup: 5-10 minutes
- Running migration: 2-5 minutes
- Updating GitHub settings: 2-3 minutes
- Total: ~30-45 minutes

#### Q5: Can I undo the migration?

**A:** Yes, if you created a backup using:
```bash
git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup
```

To restore:
```bash
cd spoke-backup
git push --mirror https://github.com/TLOBillyQ/Spoke.git
```

### Technical Questions

#### Q6: Why use `git checkout --orphan` instead of regular branch?

**A:** `git checkout --orphan` creates a branch with no parent commits, giving you a completely fresh history. This is what's needed to "rewrite all commit history as if it's a new branch."

#### Q7: What's the difference between this and a regular merge?

**A:** 
- **Regular merge**: Keeps all history from both branches
- **This migration**: Completely removes old history, starts fresh

Example:
```
Regular merge:      This migration:
main + SpokeLua     Only SpokeLua content
└── All commits     └── Single initial commit
```

#### Q8: Can I keep some commit history?

**A:** Yes, modify the migration approach:
- Instead of `git checkout --orphan`, use regular merge
- Or use `git filter-branch` to keep selected commits
- See `BRANCH_MIGRATION_GUIDE.md` for alternative approaches

#### Q9: What happens to GitHub stars, forks, and watchers?

**A:** They remain unchanged because:
- The repository URL stays the same
- The repository settings are preserved
- Only git history is changed

#### Q10: Will this break CI/CD pipelines?

**A:** Possibly, depending on your setup:
- Pipelines referencing specific commit SHAs will break
- Pipelines using branch names should continue working
- You may need to reconfigure triggers
- Test pipelines after migration

### Process Questions

#### Q11: Do I need to notify collaborators before migration?

**A:** Yes! It's crucial because:
- They'll need to delete and re-clone their local copies
- Open pull requests will be invalidated
- Any work in progress needs to be backed up
- They should expect downtime during migration

#### Q12: What if I don't have the SpokeLua branch?

**A:** The migration cannot proceed without it. You need to:
1. Verify the branch exists: `git branch -a | grep SpokeLua`
2. If it doesn't exist, create it first or fetch from correct remote
3. Ensure the branch contains the content you want

#### Q13: Can I test the migration first?

**A:** Yes! Create a test repository:
```bash
# Create test repo
git clone https://github.com/TLOBillyQ/Spoke.git spoke-test
cd spoke-test

# Run migration on test repo
./migrate-spokelua-to-main.sh

# Examine results
git log --oneline
git status

# Delete test repo when satisfied
cd ..
rm -rf spoke-test
```

#### Q14: What if something goes wrong during migration?

**A:** Stop immediately and:
1. Don't panic - you have a backup
2. Document what went wrong
3. Don't make more changes
4. Restore from backup if necessary
5. Review `BRANCH_MIGRATION_GUIDE.md` for troubleshooting
6. Ask for help if needed

#### Q15: Should I delete other branches immediately?

**A:** No, wait:
1. Complete the migration
2. Verify everything works (24-48 hours)
3. Ensure collaborators have re-cloned
4. Then delete old branches if desired

---

## 中文常见问题

### 一般问题

#### 问题1: 为什么不能完全自动化？

**答:** 由于安全限制，自动化代理无法：
- 从远程获取分支（认证问题）
- 执行 `git push --force`（安全策略）
- 修改GitHub仓库设置（需要网页认证）
- 删除远程分支（需要管理员权限）

这些操作必须由有仓库管理员权限的人手动执行。

#### 问题2: 这个迁移具体做什么？

**答:** 迁移会：
1. 获取SpokeLua分支的内容
2. 创建一个全新的提交历史
3. 用新历史替换main分支
4. 可选地删除所有其他分支
5. 使仓库看起来像刚用SpokeLua内容创建的

#### 问题3: 会丢失数据吗？

**答:** 如果遵循备份流程，数据不会永久丢失。但是：
- 所有提交历史将被重写（旧历史移除）
- 所有pull request将失效
- 所有协作者需要重新克隆
- issue中的提交引用会失效

备份允许你在需要时恢复所有内容。

#### 问题4: 迁移需要多长时间？

**答:** 通常：
- 阅读文档：15-20分钟
- 创建备份：5-10分钟
- 运行迁移：2-5分钟
- 更新GitHub设置：2-3分钟
- 总计：约30-45分钟

#### 问题5: 可以撤销迁移吗？

**答:** 可以，如果你使用以下命令创建了备份：
```bash
git clone --mirror https://github.com/TLOBillyQ/Spoke.git spoke-backup
```

恢复方法：
```bash
cd spoke-backup
git push --mirror https://github.com/TLOBillyQ/Spoke.git
```

### 技术问题

#### 问题6: 为什么使用 `git checkout --orphan` 而不是普通分支？

**答:** `git checkout --orphan` 创建一个没有父提交的分支，给你一个完全新的历史。这正是"重写所有commit history，好像是一个新分支一样"所需要的。

#### 问题7: 这和普通合并有什么区别？

**答:** 
- **普通合并**: 保留两个分支的所有历史
- **这次迁移**: 完全删除旧历史，从头开始

示例：
```
普通合并:           本次迁移:
main + SpokeLua     仅SpokeLua内容
└── 所有提交        └── 单个初始提交
```

#### 问题8: 可以保留一些提交历史吗？

**答:** 可以，修改迁移方法：
- 不使用 `git checkout --orphan`，使用普通合并
- 或使用 `git filter-branch` 保留选定的提交
- 查看 `BRANCH_MIGRATION_GUIDE.md` 了解替代方法

#### 问题9: GitHub的星标、fork和关注者会怎样？

**答:** 它们保持不变，因为：
- 仓库URL保持不变
- 仓库设置被保留
- 只有git历史改变了

#### 问题10: 会破坏CI/CD流水线吗？

**答:** 可能会，取决于你的设置：
- 引用特定提交SHA的流水线会失效
- 使用分支名称的流水线应该继续工作
- 你可能需要重新配置触发器
- 迁移后测试流水线

### 流程问题

#### 问题11: 迁移前需要通知协作者吗？

**答:** 需要！这很关键，因为：
- 他们需要删除并重新克隆本地副本
- 开放的pull request会失效
- 正在进行的工作需要备份
- 他们应该预期迁移期间的停机时间

#### 问题12: 如果我没有SpokeLua分支怎么办？

**答:** 没有该分支迁移无法进行。你需要：
1. 验证分支存在：`git branch -a | grep SpokeLua`
2. 如果不存在，先创建它或从正确的远程获取
3. 确保分支包含你想要的内容

#### 问题13: 可以先测试迁移吗？

**答:** 可以！创建测试仓库：
```bash
# 创建测试仓库
git clone https://github.com/TLOBillyQ/Spoke.git spoke-test
cd spoke-test

# 在测试仓库运行迁移
./migrate-spokelua-to-main.sh

# 检查结果
git log --oneline
git status

# 满意后删除测试仓库
cd ..
rm -rf spoke-test
```

#### 问题14: 迁移期间出错怎么办？

**答:** 立即停止并：
1. 不要慌 - 你有备份
2. 记录出了什么问题
3. 不要进行更多更改
4. 必要时从备份恢复
5. 查看 `BRANCH_MIGRATION_GUIDE.md` 故障排除
6. 需要时寻求帮助

#### 问题15: 应该立即删除其他分支吗？

**答:** 不，等待：
1. 完成迁移
2. 验证一切正常（24-48小时）
3. 确保协作者已重新克隆
4. 然后根据需要删除旧分支

### 高级问题

#### 问题16: 如何处理大型仓库？

**答:** 对于大型仓库：
- 备份可能需要更长时间
- 考虑使用 `--depth=1` 进行浅克隆测试
- 在低流量时段进行迁移
- 提前通知所有协作者
- 预期更长的push时间

#### 问题17: 能保留特定的分支吗？

**答:** 可以。在迁移脚本的清理步骤中：
```bash
# 只删除特定分支
git push origin --delete old-branch-1
git push origin --delete old-branch-2

# 保留你想要的其他分支
```

#### 问题18: 迁移后tags会怎样？

**答:** 标签：
- 旧标签仍然存在但指向旧历史
- 可能需要删除或重新创建标签
- 使用 `git tag -d <tag>` 删除本地标签
- 使用 `git push origin --delete <tag>` 删除远程标签

#### 问题19: 如何验证迁移成功？

**答:** 检查：
```bash
# 验证历史
git log --oneline  # 应该显示新的干净历史

# 验证文件
ls -la  # 所有文件应该存在

# 验证远程
git remote show origin  # 检查连接

# 在GitHub上验证
# - 访问仓库
# - 检查文件
# - 验证默认分支
```

#### 问题20: 出现"权限被拒绝"错误怎么办？

**答:** 这意味着：
- 你没有仓库的管理员权限
- GitHub认证令牌不正确
- 分支可能受保护

解决方案：
- 确认你有管理员权限
- 暂时禁用分支保护
- 检查你的GitHub认证

---

## 需要更多帮助？/ Need More Help?

- 📖 阅读完整指南 / Read full guide: `BRANCH_MIGRATION_GUIDE.md`
- ✅ 使用检查清单 / Use checklist: `MIGRATION_CHECKLIST.md`
- 🎨 查看可视化 / View visualization: `MIGRATION_VISUALIZATION.md`
- 🚀 查看快速开始 / Quick start: `MIGRATION_README.md`
- ⚠️ 了解限制 / Understand limitations: `AUTOMATION_LIMITATIONS.md`

---

**Last Updated / 最后更新**: 2026-01-06
