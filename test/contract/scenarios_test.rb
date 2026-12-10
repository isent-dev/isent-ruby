# frozen_string_literal: true

# Runs every scenario of tests/contract/scenarios.json against a Prism mock of the spec (see tests/contract/README.md).
#
#   ISENT_CONTRACT_URL=http://127.0.0.1:4010 ruby -Ilib -Itest test/contract/scenarios_test.rb
#   bundle exec rake contract   # starts workspace node_modules/.bin/prism when ISENT_CONTRACT_URL is not set

require "json"
require "minitest/autorun"
require "isent"
require_relative "../support/operations"
require_relative "../support/recording_transport"

class ScenariosTest < Minitest::Test
  URL = ENV.fetch("ISENT_CONTRACT_URL") { abort "Set ISENT_CONTRACT_URL to the Prism mock's URL." }
  SCENARIOS = IsentTest.contract_file("scenarios.json").fetch("scenarios")
  API_ERRORS = IsentTest.spec.dig("components", "schemas", "ApiError", "properties", "name", "enum")

  SCENARIOS.each_with_index do |scenario, index|
    define_method(format("test_%<index>02d %<name>s", index: index, name: scenario["name"])) { run_scenario(scenario) }
  end

  def test_every_scenario_operation_exists
    SCENARIOS.each { |scenario| assert_includes IsentTest::OPERATIONS.keys, scenario["operation"] }
  end

  private

  def run_scenario(scenario)
    options = scenario.fetch("options", {})
    transport = IsentTest::RecordingTransport.new(Isent::Transport.new)
    client = Isent::Client.new(api_key: "is_test_contract", base_url: URL,
                               max_retries: options.fetch("max_retries", 0), transport: transport)
    request_options = { idempotency_key: options["idempotency_key"], headers: options["headers"] }.compact
    path = scenario.fetch("path", {})
    query = IsentTest.symbolize(scenario.fetch("query", {}))
    body = IsentTest.symbolize(scenario.fetch("body", {}), scenario.fetch("keep", []))
    expect = scenario.fetch("expect")
    return check_rejected(scenario, client, path, query, body, request_options, transport) if expect["rejected"]

    result, error = call(scenario, client, path, query, body, request_options, transport)
    check(expect, result, error, transport)
  end

  # The SDK refuses the call with its own argument error and sends nothing.
  def check_rejected(scenario, client, path, query, body, request_options, transport)
    operation = IsentTest::OPERATIONS.fetch(scenario["operation"])

    assert_raises(ArgumentError) { operation.call(client, path, query, body, request_options) }
    assert_empty transport.exchanges, "requests sent"
  end

  def call(scenario, client, path, query, body, request_options, transport)
    if (pages = scenario.dig("paginate", "pages"))
      IsentTest::PAGINATED.fetch(scenario["operation"]).call(client, path, query, request_options).each do
        break if transport.exchanges.size >= pages
      end
      check_cursor(transport, query)
      return [nil, nil]
    end
    [IsentTest::OPERATIONS.fetch(scenario["operation"]).call(client, path, query, body, request_options), nil]
  rescue Isent::Error => e
    [nil, e]
  end

  # Every request after the first asks for the page after the last id received, and keeps the other parameters.
  def check_cursor(transport, query)
    transport.exchanges.each_cons(2) do |previous, current|
      last_id = JSON.parse(previous.response_body).fetch("data").last.fetch("id")

      assert_equal last_id, current.query["after"]
      query.each { |key, value| assert_equal value.to_s, current.query[key.to_s] }
    end
  end

  def check(expect, result, error, transport)
    last = transport.last

    assert_equal expect.fetch("attempts", 1), transport.exchanges.size, "attempts"
    assert_equal expect["status"], last.status, "status" if expect["status"]
    check_error(expect["error"], error)
    check_data(expect["data_keys"], result) if expect["data_keys"]
    check_request(expect, transport)
    check_response_headers(expect["response_headers"], result, error, last) if expect["response_headers"]
  end

  def check_error(expected, error)
    if expected.nil?
      assert_nil error, -> { "unexpected #{error.class}: #{error&.name} #{error&.message}" }
      return
    end

    refute_nil error, "expected an error"
    name = expected["name"]
    name == "$api_error" ? assert_includes(API_ERRORS, error.name) : assert_equal(name, error.name)
    assert_equal expected["status_code"], error.status_code if expected.key?("status_code")
  end

  def check_data(keys, result)
    keys.each { |key| assert result.key?(key), "data has #{key}" }
  end

  def check_request(expect, transport)
    last = transport.last
    (expect["request_headers"] || {}).each do |name, value|
      actual = last.headers[name]
      case value
      when "$present" then refute_nil actual, "request header #{name}"
      when "$absent" then assert_nil actual, "request header #{name}"

      else assert_equal value, actual, "request header #{name}"
      end
    end
    assert_equal expect["request_body"], last.json, "request body" if expect.key?("request_body")
    keys = transport.exchanges.map { |exchange| exchange.headers["idempotency-key"] }.uniq

    assert_equal 1, keys.size, "retries reuse the Idempotency-Key"
  end

  def check_response_headers(expected, result, error, last)
    headers = result ? result.last_response.headers : (error&.headers || last.response_headers)
    expected.each do |name, value|
      value == "$present" ? refute_nil(headers[name], name) : assert_equal(value, headers[name], name)
    end
  end
end
