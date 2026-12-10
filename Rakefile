# frozen_string_literal: true

require "rake/testtask"
require "rubocop/rake_task"

Rake::TestTask.new(:test) do |t|
  t.libs << "test" << "lib"
  t.test_files = FileList["test/**/*_test.rb"].exclude("test/contract/**/*")
  t.warning = true
end

desc "Run the shared contract scenarios against a Prism mock (ISENT_CONTRACT_URL, or workspace node_modules/.bin/prism)"
task :contract do
  require_relative "test/support/prism"
  IsentTest::Prism.with_mock do |url|
    sh({ "ISENT_CONTRACT_URL" => url }, FileUtils::RUBY, "-Ilib", "-Itest", "test/contract/scenarios_test.rb")
  end
end

RuboCop::RakeTask.new

RBS_LIBRARIES = %w[net-http json time date uri].freeze

desc "Validate the RBS signatures in sig/"
task :rbs do
  sh "rbs", *RBS_LIBRARIES.flat_map { |lib| ["-r", lib] }, "-I", "sig", "validate"
end

namespace :rbs do
  desc "Run the unit tests with every call into Isent checked against the RBS signatures"
  task :test do
    env = {
      "COVERAGE" => "false",
      "RBS_TEST_TARGET" => "Isent::*",
      "RBS_TEST_OPT" => [*RBS_LIBRARIES.flat_map { |lib| ["-r", lib] }, "-I", "sig"].join(" "),
      "RBS_TEST_LOGLEVEL" => "error",
      "RUBYOPT" => "-rbundler/setup -rrbs/test/setup"
    }
    files = FileList["test/*_test.rb"].map { |file| File.expand_path(file) }
    sh env, FileUtils::RUBY, "-Ilib", "-Itest", "-e", "ARGV.each { |file| require file }", *files
  end
end

task default: %i[rubocop rbs rbs:test test]
