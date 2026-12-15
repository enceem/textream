# frozen_string_literal: true

require "minitest/autorun"
require "tmpdir"
require_relative "changed_line_coverage"

class ChangedLineCoverageTest < Minitest::Test
  def test_shared_code_counts_on_both_platforms_and_only_trailing_closures_can_be_missing
    %w[Textream TextreamiOS].each do |target|
      assert ChangedLineCoverage.production_source?("Textream/Shared/TextMarker.swift", target)
    end
    records = [{ "line" => 1, "isExecutable" => true, "executionCount" => 1 }]
    completed = ChangedLineCoverage.complete_trailing_braces(records, ["func f() {", "}", "#endif", ""])
    assert_equal 4, completed.length
    refute completed.last["isExecutable"]
    assert_equal records, ChangedLineCoverage.complete_trailing_braces(records, ["func f() {", "f()", "}"])
  end

  def test_diff_parser_tracks_added_lines_across_replacements_and_hunks
    diff = <<~DIFF
      diff --git a/Textream/Textream/Example.swift b/Textream/Textream/Example.swift
      --- a/Textream/Textream/Example.swift
      +++ b/Textream/Textream/Example.swift
      @@ -2,2 +2,3 @@
       let same = 1
      -let old = 2
      +let added = 3
      +// note
      @@ -10,0 +11,2 @@
      +return added
      +}
    DIFF

    assert_equal [3, 4, 11, 12], ChangedLineCoverage.added_lines_from_diff(diff).fetch(
      "Textream/Textream/Example.swift"
    )
  end

  def test_diff_parser_ignores_deleted_file_and_deletion_only_hunks
    diff = <<~DIFF
      diff --git a/Textream/Textream/Removed.swift b/Textream/Textream/Removed.swift
      --- a/Textream/Textream/Removed.swift
      +++ /dev/null
      @@ -1 +0,0 @@
      -let removed = true
    DIFF

    assert_empty ChangedLineCoverage.added_lines_from_diff(diff)
  end

  def test_coverage_diff_uses_working_tree_line_numbers_and_includes_untracked_swift
    Dir.mktmpdir("textream-coverage-diff") do |directory|
      git(directory, "init", "-q")
      git(directory, "config", "user.email", "coverage@example.test")
      git(directory, "config", "user.name", "Coverage Test")
      tracked = File.join(directory, "Textream/Textream/Existing.swift")
      untracked = File.join(directory, "Textream/Shared/New.swift")
      FileUtils.mkdir_p(File.dirname(tracked))
      FileUtils.mkdir_p(File.dirname(untracked))
      File.write(tracked, "struct Existing {\n    func old() {}\n}\n")
      git(directory, "add", "Textream/Textream/Existing.swift")
      git(directory, "commit", "-qm", "baseline")

      # Stage one edit, then add more lines after it so a staged-only diff would
      # report different source coordinates from the files Xcode just tested.
      File.write(tracked, "struct Existing {\n    func old() {}\n    func staged() {}\n}\n")
      git(directory, "add", "Textream/Textream/Existing.swift")
      File.write(tracked, "struct Existing {\n    func old() {}\n    func staged() {}\n    func unstaged() {}\n}\n")
      File.write(untracked, "struct NewFeature {\n    func run() {}\n}\n")

      diff = ChangedLineCoverage.changed_source_diff("HEAD", repository: directory)
      changed = ChangedLineCoverage.changed_production_lines(diff, "Textream")

      assert_equal [3, 4], changed.fetch("Textream/Textream/Existing.swift")
      assert_equal [1, 2, 3], changed.fetch("Textream/Shared/New.swift")
    end
  end

  private def git(directory, *arguments)
    _stdout, stderr, status = Open3.capture3("git", *arguments, chdir: directory)
    assert status.success?, "git #{arguments.join(' ')} failed: #{stderr}"
  end

  def test_target_filter_excludes_tests_generated_files_and_other_platform
    assert ChangedLineCoverage.production_source?("Textream/Textream/SpeechTextAlignment.swift", "Textream")
    refute ChangedLineCoverage.production_source?("Textream/TextreamTests/AlignmentTests.swift", "Textream")
    refute ChangedLineCoverage.production_source?("Textream/Textream/Generated/Build.swift", "Textream")
    refute ChangedLineCoverage.production_source?("Textream/Textream/Model.generated.swift", "Textream")
    refute ChangedLineCoverage.production_source?("Textream/TextreamiOS/Speech/PromptMatcher.swift", "Textream")
    assert ChangedLineCoverage.production_source?("Textream/TextreamiOS/Speech/PromptMatcher.swift", "TextreamiOS")
  end

  def test_coverage_parser_reads_execution_counts_and_excludes_non_executable_lines
    path = File.expand_path("Textream/Textream/Example.swift")
    json = JSON.generate(
      path => [
        { "line" => 1, "isExecutable" => false },
        { "line" => 2, "isExecutable" => true, "executionCount" => 3 },
        { "line" => 3, "isExecutable" => true, "executionCount" => 0 }
      ]
    )

    records = ChangedLineCoverage.coverage_records_from_json(json, "Textream/Textream/Example.swift")
    metrics = ChangedLineCoverage.coverage_metrics([1, 2, 3], records)

    assert_equal 1, metrics[:covered]
    assert_equal 2, metrics[:executable]
    assert_in_delta 50.0, metrics[:percentage]
  end

  def test_coverage_threshold_includes_exact_eighty_percent_boundary
    records = (1..5).map do |line|
      { "line" => line, "isExecutable" => true, "executionCount" => (line == 5 ? 0 : 1) }
    end

    assert ChangedLineCoverage.coverage_metrics(1..5, records)[:passed]

    records[3]["executionCount"] = 0
    refute ChangedLineCoverage.coverage_metrics(1..5, records)[:passed]
  end

  def test_coverage_metrics_fails_when_an_added_line_is_missing_from_archive
    records = [{ "line" => 1, "isExecutable" => true, "executionCount" => 1 }]

    error = assert_raises(ChangedLineCoverage::Error) do
      ChangedLineCoverage.coverage_metrics([1, 2], records)
    end
    assert_includes error.message, "Missing xccov line data"
  end

  def test_coverage_metrics_fails_when_result_bundle_is_missing
    error = assert_raises(ChangedLineCoverage::Error) do
      ChangedLineCoverage.coverage_records("/no/such/Textream.xcresult", "Textream/Textream/Example.swift")
    end

    assert_includes error.message, "result bundle does not exist"
  end

  def test_unknown_target_and_invalid_threshold_fail_clearly
    assert_raises(ChangedLineCoverage::Error) do
      ChangedLineCoverage.production_source?("Textream/Textream/Example.swift", "Unknown")
    end
    assert_raises(ChangedLineCoverage::Error) do
      ChangedLineCoverage.run(base: "HEAD", result_bundle: __FILE__, target: "Textream", threshold: 101)
    end
  end
end
