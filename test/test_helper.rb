# frozen_string_literal: true

ENV["CI"] = "true" # To silence stdout with minitest-silence

# Coverage has to start before the library is loaded, or anything required during
# boot counts as already executed.
require "simplecov"
require "undercover/simplecov_formatter"

SimpleCov.formatters = [
  SimpleCov::Formatter::HTMLFormatter,
  Undercover::UndercoverSimplecovFormatter
]

SimpleCov.start do
  # undercover reports uncovered branches, not just uncovered lines.
  enable_coverage :branch

  add_filter "/test/"

  # Without this the denominator only counts files a test happened to load, so a
  # class with no tests at all reads as covered by being absent.
  cover "lib/**/*.rb"
end

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "shipyrd"

require "minitest/autorun"
require "mocha/minitest"
require "minitest/reporters"
require "webmock/minitest"

Minitest::Reporters.use! [Minitest::Reporters::DefaultReporter.new(color: true)]
