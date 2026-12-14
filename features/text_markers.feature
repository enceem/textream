Feature: Highlight passages for presenting
  Scenario: Recolor and undo a selection
    Given a script with repeated words, emoji and bracket cues
    When I highlight the second occurrence and recolor part of it
    Then only that occurrence has the selected backgrounds
    And I can undo, redo or remove the highlights without changing the words

  Scenario: Preserve highlights across editing and saving
    Given a highlighted passage on the second page
    When I insert a paragraph before it and reopen the saved script
    Then the original passage still has its color
    And the page order is unchanged

  Scenario Outline: Present highlighted text
    Given a script with a highlighted word
    When I present it in <mode>
    Then the word retains its background on the presenter and mirrored displays
    And the background fades as the reading position passes it
    And the word offsets are unchanged

    Examples:
      | mode            |
      | Word Tracking   |
      | Classic         |
      | Voice-Activated |

  Scenario: Director changes only unread words
    Given the first word has been read
    When I highlight an unread middle word in Director
    Then the Mac and browser display the new highlight
    And the read prefix and reading position remain unchanged
