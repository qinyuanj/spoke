# language: zh-CN
# 仓库精简-01 示例树和示例测试树不存在
# 仓库精简-02 删除示例后库门面仍可加载
Feature: 仓库精简

  Background:
    Given the repository is distributed as a library

  Scenario Outline: 仓库精简-01 示例树和示例测试树不存在
    Then the path <removed_path> does not exist

    Examples:
      | removed_path  |
      | examples      |
      | tests/examples |

  Scenario: 仓库精简-02 删除示例后库门面仍可加载
    When the library facade is loaded
    Then src.spoke is loaded
