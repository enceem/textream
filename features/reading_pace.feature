Feature: Reading pace across displays
  Scenario: Estimate a presentation
    Given a script with 4500 readable characters
    When I select 900 CPM
    Then the estimated duration is five minutes

  Scenario: Preserve source offsets
    Given a script containing emoji, combining accents, whitespace and an attached cue such as Hi[laughs]!
    When I read it in Classic mode
    Then each grapheme counts once and whitespace collapses to one space
    And cues take no time and marker ranges remain in UTF-16
    And Mac, iPhone and iPad use the same cue-boundary character count

  Scenario: Shared playback
    Given a browser, Director and external display following the same session
    When I pause, navigate and resume
    Then each receives the same position without accelerating the clock
    And older clients can ignore readingCPM and remainingSeconds
