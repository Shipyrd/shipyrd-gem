# shipyrd/shipyrd-gem

Guidance for agents working in this repository. `CLAUDE.md` is a symlink to this
file.

## What this gem does

The companion gem for [Shipyrd](https://shipyrd.io). It hooks into Kamal and pings
a Shipyrd dashboard on deploy start and finish, and wraps Shipyrd's JSON API
(`Shipyrd::Client`) for applications, destinations, locks and tokens.

This is a **published gem**, so treat its public API as public: a change that
forces users to bump a dependency needs to be the explicit intent, not a
side effect. `shipyrd/shipyrd` and `shipyrd/mcp` both consume it.

## Commands

```bash
bin/ci                  # the whole suite — see below
bin/test                # tests only
bin/console             # IRB with the gem loaded
bundle exec rubocop     # lint; -a safe autocorrect, -A includes unsafe
bundle exec rake        # test + rubocop (the default task)
bundle exec guard       # watch mode (tests + lint)
bin/release 0.4.1       # bump, tag, push, publish
```

**`bin/ci` is the definition of green. Always run it locally first. Never wait on
GitHub Actions to tell you something `bin/ci` already knows** —
`.github/workflows/main.yml` runs this very script, so a remote run is the same
suite, minutes slower, and tells you less. Run `bin/ci` before opening a PR,
after every push to one, and before calling anything finished.

Its steps, in order: rubocop, `rake test`, undercover (coverage on changed lines —
must follow the tests, which write `coverage/coverage.json`), then `gh signoff` on
success.

`bin/ci` is a plain shell script here, not the Rails
`ActiveSupport::ContinuousIntegration` shim that `shipyrd/shipyrd` and
`shipyrd/mcp` use: this is a gem, and taking activesupport as a development
dependency just to print step banners is not worth it.

Note that `bin/test` runs the `test` task, not `default`, so it does **not** lint.
`bin/ci` is the gate.

### What GitHub Actions runs

`.github/workflows/main.yml` runs one job per Ruby — 3.3, 3.4 and 4.0 — with a
named step per check, mirroring `bin/ci`. The two are kept in step by hand: a check
added to `bin/ci` belongs in the workflow too. Each check carries
`if: ${{ !cancelled() }}`, so a run reports every failure rather than stopping at
the first.

Two steps behave differently on a runner:

- **`gh signoff` is skipped**, keyed on `ENV["GITHUB_ACTIONS"]`. The runner has no
  such gh extension, and a workflow already reports its own conclusion.
- **Undercover reports nothing.** With no `--compare` ref it diffs the working
  tree, and a fresh checkout is clean. Coverage on changed lines is therefore a
  local gate only — one more reason the local run is the one that counts.

Lint is **rubocop** with `rubocop-performance`. No omakase, no `standard`. There is
no `rubocop-rails` here: this is a plain gem, not a Rails app. A clean tree reports
**zero** offences, so any output is something the current change introduced.
Rubocop's "unsafe" autocorrections can change behaviour, so always run the tests
after `-A`.

`.rubocop.yml` sets `TargetRubyVersion: 3.0` to match the gemspec's
`required_ruby_version = ">= 3.0.7"`. Raising one means raising the other.

**Users need Ruby >= 3.0.7; contributors need >= 3.2.** The gem itself still
supports the gemspec floor, and rubocop lints the library against it, but the
development bundle does not reach that far back: `undercover` declares
`required_ruby_version >= 3.2.0`, so `bundle install` cannot resolve on 3.0 or
3.1. CI covers 3.3, 3.4 and 4.0. If you need to check library behaviour on 3.0,
run it against the gemspec rather than through this Gemfile.

Note also that `SimpleCov.cover` in `test/test_helper.rb` is the current API and
`track_files` is its deprecated predecessor — simplecov 1.x prints a deprecation
notice pointing at `cover`, so do not "fix" it in the other direction.

There is no archspec here, unlike the Rails apps: `lib/shipyrd` is flat, with no
layers to assert.

`Style/FrozenStringLiteralComment` is off, matching the other repos: on Ruby 4 the
magic comment is not required.

## Comments

Add a comment only when it is absolutely necessary. Prefer making the code
self-explanatory, and let the tests be the reference for how something behaves —
a test states the intent and fails when the intent is broken, which no comment
does. Comments and code both have to be changed when behaviour changes, so a
comment that restates the code is a second thing to maintain and a second thing
to get out of date.

## Layout

- `lib/shipyrd/client.rb` — the HTTP client and the whole public API surface
- `lib/shipyrd/configuration.rb` — reads the `KAMAL_*` and `SHIPYRD_*` environment
- `lib/shipyrd/application.rb`, `destination.rb`, `user.rb` — API response wrappers
- `bin/pre-build`, `bin/pre-connect`, `bin/pre-deploy`, `bin/post-deploy` — the
  Kamal hook shims users copy into their own apps

## Testing

Minitest with mocha and WebMock. No test may reach a real Shipyrd — WebMock
stubs every request. SimpleCov writes `coverage/coverage.json` on every run,
which is what `bin/ci`'s undercover step reads. `Gemfile.lock` is gitignored, so
there is no lockfile to commit.
