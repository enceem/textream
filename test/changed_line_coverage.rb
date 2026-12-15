# frozen_string_literal: true

require "json"
require "open3"
require "optparse"

module ChangedLineCoverage
  TARGET_SOURCE_ROOTS = {
    "Textream" => "Textream/Textream/",
    "TextreamiOS" => "Textream/TextreamiOS/"
  }.freeze

  class Error < StandardError; end

  def self.added_lines_from_diff(diff)
    added_lines = Hash.new { |hash, path| hash[path] = [] }
    path = nil
    new_line = nil

    diff.each_line do |line|
      if (header = line.match(/\A\+\+\+ b\/(.+)\s*\z/))
        path = header[1]
      elsif line.match?(/\A\+\+\+ \/dev\/null\s*\z/)
        path = nil
      elsif (hunk = line.match(/\A@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/))
        new_line = hunk[1].to_i
      elsif path && new_line && line.start_with?("+") && !line.start_with?("+++")
        added_lines[path] << new_line
        new_line += 1
      elsif path && new_line && line.start_with?("-")
        next
      elsif path && new_line && !line.start_with?("\\")
        new_line += 1
      end
    end

    added_lines.transform_values(&:uniq)
  end

  def self.production_source?(path, target)
    source_root = TARGET_SOURCE_ROOTS.fetch(target) do
      raise Error, "Unknown coverage target: #{target}"
    end
    return false unless path.start_with?(source_root, "Textream/Shared/") && path.end_with?(".swift")

    components = path.split("/")
    basename = components.last
    return false if components.any? { |component| component.match?(/\A(?:generated|deriveddata)\z/i) }
    return false if basename.match?(/(?:Tests?|\.generated|_generated)\.swift\z/i)

    true
  end

  def self.changed_production_lines(diff, target)
    added_lines_from_diff(diff).each_with_object({}) do |(path, lines), result|
      result[path] = lines if production_source?(path, target)
    end
  end

  def self.changed_source_diff(base, repository: Dir.pwd)
    diff_range = "#{base}"
    tracked_diff, stderr, status = Open3.capture3(
      "git", "diff", "--unified=0", diff_range, "--", "*.swift", chdir: repository
    )
    raise Error, "Could not read git diff #{diff_range}: #{stderr.strip}" unless status.success?

    paths, stderr, status = Open3.capture3(
      "git", "ls-files", "--others", "--exclude-standard", "-z", "--", "*.swift", chdir: repository
    )
    raise Error, "Could not list untracked Swift files: #{stderr.strip}" unless status.success?

    untracked_diff = paths.split("\0").filter_map do |path|
      diff, diff_error, diff_status = Open3.capture3(
        "git", "diff", "--no-index", "--unified=0", "--", "/dev/null", path, chdir: repository
      )
      next if diff_status.success? && diff.empty?
      raise Error, "Could not diff untracked file #{path}: #{diff_error.strip}" unless diff_status.exitstatus == 1

      diff
    end.join

    tracked_diff + untracked_diff
  end

  def self.coverage_records_from_json(json, source_path)
    archive = JSON.parse(json)
    expected_path = File.expand_path(source_path)
    file_entry = archive.find do |path, records|
      records.is_a?(Array) && File.expand_path(path) == expected_path
    end
    raise Error, "No line coverage data for #{source_path}" unless file_entry

    file_entry.last.map do |record|
      unless record["line"].is_a?(Integer) && [true, false].include?(record["isExecutable"])
        raise Error, "Malformed xccov line record for #{source_path}"
      end
      if record["isExecutable"] && !record["executionCount"].is_a?(Numeric)
        raise Error, "Missing xccov execution count for #{source_path}:#{record['line']}"
      end
      record
    end
  rescue JSON::ParserError => error
    raise Error, "Could not parse xccov JSON for #{source_path}: #{error.message}"
  end

  def self.coverage_metrics(added_lines, records, threshold: 80.0)
    lines = added_lines.uniq
    records_by_line = records.to_h { |record| [record.fetch("line"), record] }
    missing_lines = lines - records_by_line.keys
    unless missing_lines.empty?
      raise Error, "Missing xccov line data for added lines: #{missing_lines.join(', ')}"
    end

    executable_records = lines.filter_map do |line|
      record = records_by_line.fetch(line)
      record if record["isExecutable"]
    end
    covered = executable_records.count { |record| record.fetch("executionCount").positive? }
    total = executable_records.length
    percentage = total.zero? ? 100.0 : (covered * 100.0 / total)

    {
      covered: covered,
      executable: total,
      percentage: percentage,
      passed: percentage >= threshold
    }
  end

  def self.coverage_records(result_bundle, source_path)
    unless File.exist?(result_bundle)
      raise Error, "Xcode result bundle does not exist: #{result_bundle}"
    end

    command = [
      "xcrun", "xccov", "view", "--archive", "--file",
      File.expand_path(source_path), "--json", result_bundle
    ]
    stdout, stderr, status = Open3.capture3(*command)
    unless status.success?
      detail = stderr.strip.empty? ? stdout.strip : stderr.strip
      raise Error, "Could not read coverage for #{source_path}: #{detail}"
    end

    records = coverage_records_from_json(stdout, source_path)
    # xccov can omit trailing closing braces and #endif directives after the last instrumented region.
    complete_trailing_braces(records, File.readlines(source_path))
  end

  def self.complete_trailing_braces(records, source)
    last = records.last&.fetch("line")
    return records unless last && source.drop(last).all? { |line| line.strip == "#endif" || line.strip.match?(/\A\}*\z/) }

    records + ((last + 1)..source.size).map { |line| { "line" => line, "isExecutable" => false } }
  end

  def self.run(base:, result_bundle:, target:, threshold: 80.0)
    raise Error, "Coverage threshold must be between 0 and 100" unless (0.0..100.0).cover?(threshold)
    raise Error, "Xcode result bundle does not exist: #{result_bundle}" unless File.exist?(result_bundle)

    diff = changed_source_diff(base)
    changed_files = changed_production_lines(diff, target)
    if changed_files.empty?
      puts "#{target}: no changed production Swift lines"
      return true
    end

    covered = 0
    executable = 0
    changed_files.each do |source_path, added_lines|
      metrics = coverage_metrics(added_lines, coverage_records(result_bundle, source_path), threshold: threshold)
      covered += metrics[:covered]
      executable += metrics[:executable]
    end

    percentage = executable.zero? ? 100.0 : covered * 100.0 / executable
    puts format(
      "%s: %d/%d added executable lines covered (%.1f%%; required %.1f%%)",
      target,
      covered,
      executable,
      percentage,
      threshold
    )
    percentage >= threshold
  end
end

if $PROGRAM_NAME == __FILE__
  options = { threshold: 80.0 }
  parser = OptionParser.new do |arguments|
    arguments.banner = "Usage: ruby test/changed_line_coverage.rb --base REF --result-bundle PATH --target Textream|TextreamiOS"
    arguments.on("--base REF", "Base ref for committed and working-tree Swift changes") { |value| options[:base] = value }
    arguments.on("--result-bundle PATH", "Platform-specific Xcode .xcresult bundle") { |value| options[:result_bundle] = value }
    arguments.on("--target TARGET", ChangedLineCoverage::TARGET_SOURCE_ROOTS.keys) do |value|
      options[:target] = value
    end
    arguments.on("--threshold PERCENT", Float, "Minimum added executable-line coverage (default: 80)") do |value|
      options[:threshold] = value
    end
  end

  begin
    parser.parse!
    missing_options = %i[base result_bundle target].reject { |key| options[key] }
    raise ChangedLineCoverage::Error, "Missing required options: #{missing_options.join(', ')}" unless missing_options.empty?

    exit(ChangedLineCoverage.run(**options) ? 0 : 1)
  rescue ChangedLineCoverage::Error, OptionParser::ParseError => error
    warn "Changed-line coverage gate: #{error.message}"
    warn parser
    exit 1
  end
end
