# frozen_string_literal: true

require "test_helper"
require "pp"

# Client configuration, headers, retries, idempotency and errors.
class HttpTest < IsentTest::Case
  UUID_V7 = /\A\h{8}-\h{4}-7\h{3}-[89ab]\h{3}-\h{12}\z/
  LIST = { object: "list", has_more: false, data: [] }.freeze
  EMAIL = { to: "amira@example.com", subject: "Hi", html: "<p>Hi</p>" }.freeze

  # -- configuration ----------------------------------------------------------------------------------------------

  def test_the_api_key_comes_from_the_argument_or_the_environment
    assert_raises(Isent::MissingApiKeyError) { Isent::Client.new }
    error = assert_raises(Isent::MissingApiKeyError) { Isent::Client.new(api_key: "  ") }
    assert_equal "missing_api_key", error.name
    assert_nil error.status_code
    ENV["ISENT_API_KEY"] = "is_test_env"
    stub = stub_request(:get, "https://api.isent.dev/v1/domains")
           .with(headers: { "Authorization" => "Bearer is_test_env" }).to_return(json(200, LIST))
    Isent::Client.new.domains.list

    assert_requested stub
  end

  def test_the_base_url_comes_from_the_argument_the_environment_or_the_default
    assert_equal "https://api.isent.dev/v1", Isent::Client.new(api_key: "k").base_url
    ENV["ISENT_BASE_URL"] = "http://localhost:4010/"

    assert_equal "http://localhost:4010", Isent::Client.new(api_key: "k").base_url
    assert_equal "https://eu.example/v1", Isent::Client.new(api_key: "k", base_url: "https://eu.example/v1//").base_url
  end

  def test_defaults
    c = Isent::Client.new(api_key: "k")

    assert_equal 30, c.timeout
    assert_equal 2, c.max_retries
  end

  def test_inspect_never_shows_the_key
    c = Isent::Client.new(api_key: IsentTest::KEY, base_url: IsentTest::BASE, headers: { "X-Auth" => "hdr_secret" })
    [c, c.send(:requester), c.emails, c.webhooks.deliveries].each do |object|
      texts = [object.inspect, object.to_s, "client: #{object}", PP.pp(object, +""), capture_io { p object }.first]
      texts.each do |text|
        refute_includes text, IsentTest::KEY
        refute_includes text, "hdr_secret"
      end
    end
  end

  def test_standard_and_custom_headers
    stub = stub_request(:get, "#{IsentTest::BASE}/domains").with(
      headers: { "Authorization" => "Bearer #{IsentTest::KEY}", "User-Agent" => "isent-ruby/#{Isent::VERSION}",
                 "Accept" => "application/json", "X-Team" => "ops", "X-Call" => "1" }
    ).to_return(json(200, LIST))
    client(headers: { "X-Team" => "ops" }).domains.list(request_options: { headers: { "X-Call" => "1" } })

    assert_requested stub
  end

  def test_a_caller_cannot_replace_the_authorization_header
    stub = stub_request(:get, "#{IsentTest::BASE}/domains")
           .with(headers: { "Authorization" => "Bearer #{IsentTest::KEY}" }).to_return(json(200, LIST))
    client(headers: { "Authorization" => "Bearer other" }).domains.list

    assert_requested stub
  end

  def test_timeouts_per_client_and_per_call
    transport = IsentTest::RecordingTransport.new { |**| Isent::Transport::Result.new(status: 200, headers: {}, body: "{}") }
    c = client(timeout: 5, transport: transport)
    c.domains.list
    c.domains.list(request_options: { timeout: 1.5 })

    assert_equal [5, 1.5], transport.exchanges.map(&:timeout)
  end

  def test_response_headers_are_reachable
    stub_api(:post, "/emails", body: { id: "em_1" },
                               headers: { "idempotent-replayed" => "true", "RateLimit-Limit" => "10",
                                          "ratelimit-remaining" => "9", "ratelimit-reset" => "1",
                                          "x-vercel-id" => "fra1::abc" })
    email = client.emails.send(**EMAIL)
    response = email.last_response

    assert_equal 200, response.status
    assert_predicate response, :idempotent_replayed?
    assert_equal "10", response.headers["ratelimit-limit"]
    assert_equal 9, response.rate_limit.remaining
    assert_equal 10, response.rate_limit.limit
    assert_equal 1, response.rate_limit.reset
    assert_equal "fra1::abc", response.request_id
    assert_equal "#<Isent::Response status=200>", response.inspect
  end

  # -- idempotency ------------------------------------------------------------------------------------------------

  def test_sends_get_a_generated_uuid_v7_idempotency_key
    keys = []
    stub_request(:post, %r{/v1/(emails|emails/batch|events)\z}).to_return do |request|
      keys << request.headers["Idempotency-Key"]
      json(200, { id: "x" })
    end
    c = client
    c.emails.send(**EMAIL)
    c.emails.batch([EMAIL])
    c.events.send(event: "signed_up", email: "a@x.io")

    assert_equal 3, keys.size
    keys.each { |key| assert_match UUID_V7, key }
    assert_equal 3, keys.uniq.size
  end

  def test_a_callers_key_is_used_as_given_from_options_or_headers
    stub = stub_request(:post, "#{IsentTest::BASE}/emails")
           .with(headers: { "Idempotency-Key" => "order-42" }).to_return(json(200, { id: "x" }))
    client.emails.send(**EMAIL, request_options: { idempotency_key: "order-42" })
    client.emails.send(**EMAIL, request_options: { headers: { "IDEMPOTENCY-KEY" => "order-42" } })

    assert_requested stub, times: 2
  end

  def test_a_blank_key_counts_as_absent
    transport = IsentTest::RecordingTransport.new { |**| Isent::Transport::Result.new(status: 200, headers: {}, body: "{}") }
    c = client(transport: transport)
    c.emails.send(**EMAIL, request_options: { idempotency_key: "  " })
    c.emails.send(**EMAIL, request_options: { headers: { "Idempotency-Key" => "" } })
    c.events.send(event: "x.y", email: "a@x.io",
                  request_options: { idempotency_key: "", headers: { "idempotency-key" => " " } })

    transport.exchanges.each do |exchange|
      assert_match UUID_V7, exchange.headers["idempotency-key"]
      assert_equal(1, exchange.headers.keys.count { |key| key.casecmp?("idempotency-key") })
    end
  end

  def test_no_key_on_other_operations
    transport = IsentTest::RecordingTransport.new { |**| Isent::Transport::Result.new(status: 200, headers: {}, body: "{}") }
    c = client(transport: transport)
    c.domains.create(name: "a.io", request_options: { idempotency_key: "ignored" })
    c.broadcasts.send("bc_1")
    c.contacts.create(email: "a@x.io")
    c.domains.list(request_options: { headers: { "Idempotency-Key" => "per-call-header" } })

    transport.exchanges.each { |exchange| refute exchange.headers.key?("idempotency-key") }
  end

  # A client-wide Idempotency-Key would make every later send a replay of the first: it is never sent. The idempotent
  # operations send their own key once, or a per-call key (option or header); other operations send none.
  def test_a_client_wide_key_is_ignored_by_the_idempotent_operations
    transport = IsentTest::RecordingTransport.new { |**| Isent::Transport::Result.new(status: 200, headers: {}, body: "{}") }
    c = client(transport: transport, headers: { "Idempotency-Key" => "client-wide" })
    sends = {
      "emails.send" => ->(**options) { c.emails.send(**EMAIL, **options) },
      "emails.batch" => ->(**options) { c.emails.batch([EMAIL], **options) },
      "events.send" => ->(**options) { c.events.send(event: "x.y", email: "a@x.io", **options) }
    }
    sends.each do |name, call|
      transport.exchanges.clear
      call.call
      call.call
      call.call(request_options: { idempotency_key: " " })
      call.call(request_options: { headers: { "Idempotency-Key" => "per-call-header" } })
      call.call(request_options: { idempotency_key: "per-call-option" })
      keys = transport.exchanges.map do |exchange|
        assert_equal(1, exchange.headers.keys.count { |key| key.casecmp?("idempotency-key") }, name)
        exchange.headers["idempotency-key"]
      end

      keys.first(3).each { |key| assert_match UUID_V7, key, name }
      assert_equal 3, keys.first(3).uniq.size, name
      assert_equal %w[per-call-header per-call-option], keys.last(2), name
    end

    transport.exchanges.clear
    c.contacts.create(email: "a@x.io")
    c.domains.list

    transport.exchanges.each { |exchange| refute exchange.headers.key?("idempotency-key") }
  end

  def test_retries_reuse_the_key
    answers = [503, 500, 200]
    transport = IsentTest::RecordingTransport.new do |**|
      status = answers.shift
      Isent::Transport::Result.new(status: status, headers: {}, body: status == 200 ? '{"id":"em_1"}' : "{}")
    end
    c = client(transport: transport)

    without_sleeping(c) { assert_equal "em_1", c.emails.send(**EMAIL).id }
    keys = transport.exchanges.map { |exchange| exchange.headers["idempotency-key"] }

    assert_equal 3, keys.size
    assert_equal 1, keys.uniq.size
    assert_match UUID_V7, keys.first
  end

  # -- retries ----------------------------------------------------------------------------------------------------

  def test_gets_are_retried_on_429_and_5xx_with_backoff
    stub_request(:get, "#{IsentTest::BASE}/domains")
      .to_return(json(429, { name: "rate_limit_exceeded", message: "slow down" }))
      .then.to_return(json(502, {}))
      .then.to_return(json(200, LIST))
    c = client
    waits = without_sleeping(c) { c.domains.list }

    assert_equal 2, waits.size
    assert_operator waits[0], :<, 0.5
    assert_operator waits[1], :<, 1.0
  end

  def test_retry_after_seconds_and_http_dates_are_honoured
    later = (Time.now + 30).httpdate
    stub_request(:get, "#{IsentTest::BASE}/domains")
      .to_return(json(429, { name: "rate_limit_exceeded", message: "x" }, { "retry-after" => "2" }))
      .then.to_return(json(503, { name: "internal_server_error", message: "x" }, { "retry-after" => later }))
      .then.to_return(json(200, LIST))
    c = client(max_retries: 2)
    waits = without_sleeping(c) { c.domains.list }

    assert_in_delta 2.0, waits[0]
    assert_in_delta 30.0, waits[1], 2.0
  end

  def test_a_retry_after_over_60_seconds_is_not_waited_for
    stub = stub_request(:get, "#{IsentTest::BASE}/domains")
           .to_return(json(429, { name: "rate_limit_exceeded", message: "x" }, { "retry-after" => "61" }))
    c = client
    waits = without_sleeping(c) { assert_raises(Isent::RateLimitError) { c.domains.list } }

    assert_empty waits
    assert_requested stub, times: 1
  end

  def test_no_retry_on_501_and_4xx
    stub501 = stub_request(:get, "#{IsentTest::BASE}/domains")
              .to_return(json(501, { name: "not_implemented", message: "x" }))
    assert_raises(Isent::ServerError) { client.domains.list }
    assert_requested stub501, times: 1
    stub404 = stub_request(:get,
                           "#{IsentTest::BASE}/domains/x").to_return(json(404, { name: "not_found", message: "x" }))
    assert_raises(Isent::NotFoundError) { client.domains.get("x") }
    assert_requested stub404, times: 1
  end

  def test_posts_without_a_key_are_not_retried
    stub = stub_request(:post, "#{IsentTest::BASE}/domains").to_return(json(503, {}))
    assert_raises(Isent::ServerError) { client.domains.create(name: "a.io") }
    assert_requested stub, times: 1
    WebMock::RequestRegistry.instance.reset!
    stub = stub_request(:post, "#{IsentTest::BASE}/domains").to_timeout
    assert_raises(Isent::TimeoutError) { client.domains.create(name: "a.io") }
    assert_requested stub, times: 1
  end

  def test_network_errors_and_timeouts_are_retried_then_raised
    stub = stub_request(:get, "#{IsentTest::BASE}/domains").to_raise(Errno::ECONNREFUSED)
    c = client
    error = nil
    waits = without_sleeping(c) { error = assert_raises(Isent::ConnectionError) { c.domains.list } }

    assert_equal "network_error", error.name
    assert_nil error.status_code
    assert_empty error.headers
    assert_equal 2, waits.size
    assert_requested stub, times: 3
    stub_request(:get, "#{IsentTest::BASE}/topics").to_timeout
    error = nil

    without_sleeping(c) { error = assert_raises(Isent::TimeoutError) { c.topics.list } }

    assert_equal "timeout", error.name
  end

  def test_max_retries_per_client_and_per_call
    stub = stub_request(:get, "#{IsentTest::BASE}/domains").to_return(json(500, {}))
    c = client(max_retries: 0)
    assert_raises(Isent::ServerError) { c.domains.list }
    assert_requested stub, times: 1
    WebMock::RequestRegistry.instance.reset!

    without_sleeping(c) { assert_raises(Isent::ServerError) { c.domains.list(request_options: { max_retries: 3 }) } }

    assert_requested stub, times: 4
  end

  def test_other_transport_failures_are_network_errors
    [SocketError.new("getaddrinfo"), EOFError.new, OpenSSL::SSL::SSLError.new("bad cert"),
     Net::HTTPBadResponse.new("bad")].each do |failure|
      stub_request(:get, "#{IsentTest::BASE}/domains").to_raise(failure)
      error = assert_raises(Isent::ConnectionError) { client(max_retries: 0).domains.list }
      assert_equal "network_error", error.name
    end
  end

  # -- errors -----------------------------------------------------------------------------------------------------

  def test_api_errors_carry_name_message_status_request_id_and_headers
    stub_api(:post, "/emails", status: 422,
                               body: { statusCode: 0, name: "invalid_from_address", message: "Verify the domain." },
                               headers: { "x-request-id" => "req_9", "x-vercel-id" => "fra1::x" })
    error = assert_raises(Isent::UnprocessableEntityError) { client.emails.send(**EMAIL) }

    assert_equal "invalid_from_address", error.name
    assert_equal "Verify the domain.", error.message
    assert_equal 422, error.status_code
    assert_equal "req_9", error.request_id
    assert_equal "fra1::x", error.headers["x-vercel-id"]
    assert_equal({ name: "invalid_from_address", status_code: 422, message: "Verify the domain.", request_id: "req_9" },
                 error.to_h)
    assert_kind_of Isent::ClientError, error
    assert_kind_of Isent::APIError, error
  end

  def test_error_classes_by_status
    { 400 => Isent::BadRequestError, 401 => Isent::AuthenticationError, 403 => Isent::PermissionDeniedError,
      404 => Isent::NotFoundError, 409 => Isent::ConflictError, 413 => Isent::PayloadTooLargeError,
      422 => Isent::UnprocessableEntityError, 429 => Isent::RateLimitError, 418 => Isent::ClientError,
      500 => Isent::ServerError, 503 => Isent::ServerError }.each do |status, klass|
      stub_api(:post, "/domains", status: status, body: { name: "x", message: "y" }, headers: { "x-vercel-id" => "v1" })
      error = assert_raises(klass) { client.domains.create(name: "a.io") }
      assert_equal status, error.status_code
      assert_equal "v1", error.request_id
    end
  end

  def test_unknown_error_names_are_kept
    stub_api(:get, "/domains", status: 400, body: { name: "brand_new_error", message: "New." })

    assert_equal "brand_new_error", assert_raises(Isent::BadRequestError) { client.domains.list }.name
  end

  def test_an_error_without_the_json_body_is_an_unknown_error
    stub_request(:get, "#{IsentTest::BASE}/domains/x").to_return(status: 404, body: "<html>Not Found</html>")
    error = assert_raises(Isent::NotFoundError) { client.domains.get("x") }

    assert_equal "unknown_error", error.name
    assert_equal 404, error.status_code
    stub_request(:get, "#{IsentTest::BASE}/domains/y").to_return(status: 400, body: '{"error":"x"}')

    assert_equal "unknown_error", assert_raises(Isent::BadRequestError) { client.domains.get("y") }.name
  end

  def test_a_success_body_that_is_not_json_is_an_unknown_error
    stub_request(:get, "#{IsentTest::BASE}/domains/x").to_return(status: 200, body: "oops")
    error = assert_raises(Isent::APIError) { client.domains.get("x") }

    assert_equal "unknown_error", error.name
    assert_equal 200, error.status_code
  end

  def test_error_hierarchy
    assert_operator Isent::TimeoutError, :<, Isent::ConnectionError
    assert_operator Isent::RateLimitError, :<, Isent::ClientError
    assert_operator Isent::WebhookVerificationError, :<, Isent::Error
    assert_operator Isent::Error, :<, StandardError
    assert_equal Isent::APIError, Isent::APIError.for_status(302)
  end
end
