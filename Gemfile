# frozen_string_literal: true

source "https://rubygems.org"

# Specify your gem's dependencies in shipyrd.gemspec
gemspec

gem "gem-release", "~> 2.2"
gem "guard", "~> 2.18"
gem "guard-minitest", "~> 2.4"
gem "guard-rubocop", "~> 1.5"
gem "minitest", "~> 5.20"
gem "minitest-reporters", "~> 1.3"
gem "minitest-silence"
gem "mocha", "~> 3.1.0"
gem "rake", "~> 13.0"

# Lint. RuboCop directly — no omakase, no standard. There is no rubocop-rails
# here: this is a plain gem, not a Rails app.
gem "rubocop"
gem "rubocop-performance"

# Test coverage, and flagging methods changed without tests.
# [https://github.com/grodowski/undercover]
gem "simplecov"
gem "undercover"

gem "webmock", "~> 3.23"
