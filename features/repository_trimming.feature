# language: zh-CN
# 仓库精简-01 示例树和示例测试树不存在
# 仓库精简-02 删除示例后库门面仍可加载
功能: 仓库精简

  背景:
    假如 the repository is distributed as a library

  场景大纲: 仓库精简-01 示例树和示例测试树不存在
    那么 the path <removed_path> does not exist
    并且 the removed path is <expected_removed_path>

    例子:
      | removed_path  | expected_removed_path |
      | examples      | examples              |
      | tests/examples | tests/examples        |

  场景: 仓库精简-02 删除示例后库门面仍可加载
    当 the library facade is loaded
    那么 src.spoke is loaded
