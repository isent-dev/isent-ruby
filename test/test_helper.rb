# frozen_string_literal: true

if ENV["COVERAGE"] != "false"
  require "simplecov"
  SimpleCov.start do
    respond_to?(:skip) ? skip("/test/") : add_filter("/test/") # skip replaces add_filter in newer SimpleCov
    enable_coverage :branch
    minimum_coverage line: 95, branch: 85
  end
end

require "json"
require "minitest/autorun"
require "webmock/minitest"
require "isent"
require_relative "support/operations"
require_relative "support/recording_transport"

module IsentTest
  BASE = "https://api.isent.test/v1"
  KEY = "is_test_unit"

  # Helpers for the unit tests: a client on a fake host, JSON stubs and no real waiting between retries.
  module Helpers
    def client(**)
      Isent::Client.new(api_key: KEY, base_url: BASE, **)
    end

    def json(status = 200, body = {}, headers = {})
      { status: status, body: JSON.generate(body), headers: { "content-type" => "application/json" }.merge(headers) }
    end

    def stub_api(method, path, status: 200, body: {}, headers: {})
      stub_request(method, /\A#{Regexp.escape(BASE + path)}(\?.*)?\z/).to_return(json(status, body, headers))
    end

    # Runs the block with retries that record their waits instead of sleeping; returns the waits.
    def without_sleeping(client)
      waits = []
      requester = client.__send__(:requester)
      requester.instance_variable_set(:@test_waits, waits)
      unless requester.singleton_methods.include?(:pause)
        requester.define_singleton_method(:pause) { |seconds| @test_waits << seconds }
      end
      yield
      waits
    end

    # Tests that pass values the RBS signatures rule out skip themselves under the RBS runtime check (rake rbs:test).
    def skip_outside_signatures
      skip "passes values outside the RBS signatures" if ENV["RBS_TEST_TARGET"]
    end

    def body_of(request)
      JSON.parse(request.body)
    end

    # The parsed JSON bodies of the requests sent to `path`, in order (identical requests once per send).
    def sent_bodies(method, path)
      uri = URI.parse(BASE + path)
      WebMock::RequestRegistry.instance.requested_signatures.hash.flat_map do |signature, count|
        next [] unless signature.method == method && signature.uri.path == uri.path

        [JSON.parse(signature.body)] * count
      end
    end
  end
end

module IsentTest
  # The base of the unit tests: ISENT_* variables are cleared for each test and restored after it.
  class Case < Minitest::Test
    include Helpers

    def setup
      super
      @saved_env = ENV.to_h.slice("ISENT_API_KEY", "ISENT_BASE_URL")
      ENV.delete("ISENT_API_KEY")
      ENV.delete("ISENT_BASE_URL")
    end

    def teardown
      ENV.delete("ISENT_API_KEY")
      ENV.delete("ISENT_BASE_URL")
      ENV.update(@saved_env)
      super
    end
  end
end
