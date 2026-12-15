Feature: German speaking practice
  Scenario: Compare similar words without recording
    Given I start a minimal pair exercise
    Then I must listen before choosing a word
    And the answer stays hidden until I choose correctly
    And the microphone remains off

  Scenario: Recognize a word without grading individual sounds
    Given I select Swiss Standard German
    When I request recording for an exercise
    Then only on-device recognition may transcribe the attempt
    And uncertain audio does not change my score or streak
    And leaving practice deletes the temporary recording

  Scenario: A successful retry scores once
    Given my first answer was incorrect
    When I give the correct answer twice for the same item
    Then I receive five points once
    And local review includes the missed word

  Scenario: Prepare for a presentation
    Given I select the five minute warm-up
    When I pause, resume, skip a step and stop
    Then no points or attempts are recorded
    And no microphone permission is requested

  Scenario: Personal practice
    Given my script contains "[Pause] Küche und Küche, Tschüss!"
    When I choose personal practice
    Then each difficult word appears once with its target letters highlighted
    And stage directions are excluded
