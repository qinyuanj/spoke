# language: zh-CN
# 响应式核心-01 状态变化时 effect 重新运行
# 响应式核心-02 依赖变化时 memo 才重新计算
# 响应式核心-03 effect 重新运行前先执行清理
# 响应式核心-04 释放树时清理 effect
功能: 响应式核心

  背景:
    假如 a spoke tree

  场景大纲: 响应式核心-01 状态变化时 effect 重新运行
    假如 a state named <state_name> holding <initial_value>
    并且 the state is named <expected_state_name>
    并且 the state initially holds <expected_initial_value>
    并且 an effect that observes the state
    当 the state is set to <new_value>
    那么 the effect has run <expected_runs> times
    并且 the effect last observed <expected_value>

    例子:
      | state_name | initial_value | expected_state_name | expected_initial_value | new_value | expected_runs | expected_value |
      | counter    | 0             | counter             | 0                      | 7         | 2             | 7              |
      | counter    | 3             | counter             | 3                      | 3         | 1             | 3              |
      | level      | 1             | level               | 1                      | 2         | 2             | 2              |

  场景大纲: 响应式核心-02 依赖变化时 memo 才重新计算
    假如 a state named counter holding <initial_value>
    并且 the state initially holds <expected_initial_value>
    并且 a memo that doubles the state
    当 the state is set to <new_value>
    那么 the memo value is <expected_memo>
    并且 the memo has computed <expected_computes> times

    例子:
      | initial_value | expected_initial_value | new_value | expected_memo | expected_computes |
      | 2             | 2                      | 5         | 10            | 2                 |
      | 4             | 4                      | 4         | 8             | 1                 |

  场景大纲: 响应式核心-03 effect 重新运行前先执行清理
    假如 a state named counter holding <initial_value>
    并且 an effect that logs mount and cleanup
    当 the state is set to <new_value>
    那么 the effect log is <expected_log>

    例子:
      | initial_value | new_value | expected_log              |
      | 0             | 1         | mount:0,cleanup:0,mount:1 |
      | 5             | 5         | mount:5                   |

  场景: 响应式核心-04 释放树时清理 effect
    假如 a state holding zero
    并且 an effect that logs mount and cleanup
    当 the tree is disposed
    那么 every mount has a matching cleanup
