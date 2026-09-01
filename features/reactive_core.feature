Feature: Reactive core

  Background:
    Given a spoke tree

  Scenario Outline: an effect reruns when the state it observes changes
    Given a state named <state_name> holding <initial_value>
    And an effect that observes the state
    When the state is set to <new_value>
    Then the effect has run <expected_runs> times
    And the effect last observed <expected_value>

    Examples:
      | state_name | initial_value | new_value | expected_runs | expected_value |
      | counter    | 0             | 7         | 2             | 7              |
      | counter    | 3             | 3         | 1             | 3              |
      | level      | 1             | 2         | 2             | 2              |

  Scenario Outline: a memo recomputes only when its dependency changes
    Given a state named <state_name> holding <initial_value>
    And a memo that doubles the state
    When the state is set to <new_value>
    Then the memo value is <expected_memo>
    And the memo has computed <expected_computes> times

    Examples:
      | state_name | initial_value | new_value | expected_memo | expected_computes |
      | counter    | 2             | 5         | 10            | 2                 |
      | counter    | 4             | 4         | 8             | 1                 |

  Scenario Outline: effect cleanup runs before the effect reruns
    Given a state named <state_name> holding <initial_value>
    And an effect that logs mount and cleanup
    When the state is set to <new_value>
    Then the effect log is <expected_log>

    Examples:
      | state_name | initial_value | new_value | expected_log              |
      | counter    | 0             | 1         | mount:0,cleanup:0,mount:1 |
      | counter    | 5             | 5         | mount:5                   |

  Scenario: disposing the tree cleans up its effects
    Given a state holding zero
    And an effect that logs mount and cleanup
    When the tree is disposed
    Then every mount has a matching cleanup
