@macos
Feature: Configure updates for direct downloads
  Scenario: Start with no update repository
    Given the update repository is unset
    When Textream launches
    Then it makes no GitHub update request
    And the application menu offers no update check

  Scenario: Opt in to release checks
    Given a direct-download build has a configured GitHub repository
    When Textream checks for updates
    Then it queries the configured repository for the latest release

  Scenario: Use App Store updates
    Given an App Store build
    When Textream launches
    Then the App Store manages updates
