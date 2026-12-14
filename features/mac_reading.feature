@macos
Feature: Read a script on Mac
  As a presenter
  I want to control a prompt while speaking
  So that I can deliver a script at my own pace

  Scenario: Start Classic mode without microphone access
    Given a presenter has entered a script and selected Classic mode
    When they start the prompt
    Then the prompt begins at the current reading position
    And microphone and speech permissions are not requested

  Scenario: Pause and resume a Classic prompt
    Given a Classic prompt is moving through a script
    When the presenter pauses and resumes it
    Then the prompt remains at the same reading position while paused
    And continues from there after resuming

  Scenario: Follow recognized speech
    Given the presenter has granted speech permission
    And Word Tracking is selected
    When recognized speech matches the script
    Then the matching words are highlighted as reading advances

  Scenario: Pause Voice-Activated mode during silence
    Given Voice-Activated mode is running
    When the presenter becomes silent and then speaks again
    Then scrolling pauses during silence and resumes with speech

  Scenario: Report sustained microphone silence without blaming Teams
    Given microphone input has remained silent
    When Textream checks microphone health
    Then the warning distinguishes silence from speech that is not recognized
    And the warning does not claim Teams has exclusive microphone access

  Scenario: Distinguish incoming audio from unrecognized speech
    Given audio is reaching Textream but speech has not been recognized
    When Textream checks microphone health
    Then the warning says audio is reaching Textream rather than calling the microphone unavailable

  Scenario: Check a local model before reading
    Given I selected a local model in Guidance
    When I test guidance across a rolling transcription window
    Then the completed transcript retains its confirmed words
    And words in overlapping audio are displayed only once
    And stopping includes the final pending audio

  Scenario: A selected local model is missing
    Given I selected a local model that was removed from disk
    When I start Word Tracking
    Then I see instructions to download the missing model again
    And Textream does not switch to Apple recognition
