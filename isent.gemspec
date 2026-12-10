# frozen_string_literal: true

require_relative "lib/isent/version"

Gem::Specification.new do |spec|
  spec.name = "isent"
  spec.version = Isent::VERSION
  spec.authors = ["isent"]
  spec.summary = "The official Ruby SDK for the isent email API."
  spec.description = "Send email, manage domains, contacts, broadcasts and templates, and verify webhooks with the " \
                     "isent API. Retries, idempotency, pagination, attachments and an ActionMailer delivery method; " \
                     "no runtime dependencies."
  spec.homepage = "https://isent.dev"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"

  spec.metadata = {
    "homepage_uri" => "https://isent.dev",
    "documentation_uri" => "https://isent.dev/docs",
    "source_code_uri" => "https://github.com/isent-dev/isent-ruby",
    "changelog_uri" => "https://github.com/isent-dev/isent-ruby/blob/main/CHANGELOG.md",
    "bug_tracker_uri" => "https://github.com/isent-dev/isent-ruby/issues",
    "rubygems_mfa_required" => "true"
  }

  spec.files = Dir["lib/**/*.rb", "sig/**/*.rbs", "README.md", "CHANGELOG.md", "LICENSE"].sort
  spec.require_paths = ["lib"]
end
