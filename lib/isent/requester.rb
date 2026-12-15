# frozen_string_literal: true

require "json"
require "date"

module Isent
  # Sends and retries API requests, returning JSON or binary data on success and raising {Isent::Error} on failure.
  # @api private
  class Requester
    # Per-call options, the `request_options:` keyword of every method.
    REQUEST_OPTIONS = %i[idempotency_key timeout headers max_retries].freeze
    # A retry-after longer than this is not waited for: the error is raised instead.
    MAX_RETRY_AFTER = 60.0

    attr_reader :base_url, :timeout, :max_retries, :transport

    def initialize(api_key:, base_url:, timeout:, max_retries:, headers:, transport:)
      @api_key = api_key
      @base_url = base_url
      @timeout = timeout
      @max_retries = max_retries
      # An Idempotency-Key in the client's headers is never sent: a fixed key would turn every later send into a
      # replay of the first.
      @headers = Util.lowercase_keys(headers).except("idempotency-key")
      @transport = transport
    end

    # Never shows the API key or the client's headers.
    def inspect
      "#<#{self.class.name} base_url=#{base_url.inspect}>"
    end

    # Checks the `request_options:` hash of a call and returns it with symbol keys.
    def self.options(request_options)
      return {} if request_options.nil?
      raise ArgumentError, "request_options must be a Hash" unless request_options.is_a?(Hash)

      options = request_options.transform_keys(&:to_sym)
      unknown = options.keys - REQUEST_OPTIONS
      raise ArgumentError, "unknown request option#{"s" if unknown.size > 1}: #{unknown.join(", ")}" if unknown.any?

      options
    end

    # The timeout a call runs with: its own, else the client's.
    def timeout_for(options)
      options[:timeout] || timeout
    end

    # Sends the request (with retries) and returns `[data, Isent::Response]`, or raises an {Isent::Error}.
    #
    # `idempotent: true` marks the operations that take an Idempotency-Key (emails.send, emails.batch, events.send):
    # the caller's key is used when it is not blank, a UUID v7 otherwise. Only GETs and requests with a key are retried.
    def request(method, path, query: nil, body: nil, idempotent: false, binary: false, options: {})
      # Only emails.send, emails.batch and events.send carry a key, also when the call's headers name one.
      extra = Util.lowercase_keys(options[:headers]).except("idempotency-key")
      key = idempotency_key(idempotent, options)
      headers = build_headers(extra, key, body)
      headers["accept"] = "application/octet-stream" if binary
      url = build_url(path, query)
      payload = body.nil? ? nil : JSON.generate(prepare(body))
      retryable = method == :get || !key.nil?
      call = { method: method, url: url, headers: headers, body: payload, timeout: timeout_for(options) }
      raw = run(call, retryable, options.fetch(:max_retries, max_retries))
      parse(raw, binary)
    end

    private

    def idempotency_key(idempotent, options)
      return nil unless idempotent

      header = Util.lowercase_keys(options[:headers])["idempotency-key"]
      [options[:idempotency_key], header].find { |value| !Util.blank?(value) }&.to_s || Util.uuid_v7
    end

    def build_headers(extra, key, body)
      headers = { "accept" => "application/json", "user-agent" => "isent-ruby/#{VERSION}" }
      headers.merge!(@headers, extra)
      headers["authorization"] = "Bearer #{@api_key}"
      headers["content-type"] = "application/json" unless body.nil?
      headers["idempotency-key"] = key if key
      headers
    end

    def build_url(path, query)
      url = "#{base_url}#{path}"
      pairs = (query || {}).compact
      pairs.empty? ? url : "#{url}?#{URI.encode_www_form(pairs)}"
    end

    # Times and dates become ISO 8601 strings; everything else goes to JSON as given (keys are never rewritten).
    def prepare(value)
      case value
      when Hash then value.transform_values { |item| prepare(item) }
      when Array then value.map { |item| prepare(item) }
      when Time, DateTime then value.to_time.utc.iso8601(3)
      when Date then value.iso8601
      else value
      end
    end

    def run(call, retryable, max_retries)
      (0..).each do |attempt|
        can_retry = retryable && attempt < max_retries
        raw = begin
          transport.call(**call)
        rescue ConnectionError
          raise unless can_retry

          pause(Util.backoff(attempt))
          next
        end
        return raw if (200..299).cover?(raw.status)

        pause(retry_wait(raw, can_retry, attempt))
      end
    end

    # The seconds to wait before retrying an error answer; raises the error when it is not retried.
    def retry_wait(raw, can_retry, attempt)
      error = api_error(raw)
      transient = raw.status == 429 || (raw.status >= 500 && raw.status != 501)
      raise error unless can_retry && transient

      retry_after = Util.parse_retry_after(raw.headers["retry-after"])
      raise error if retry_after && retry_after > MAX_RETRY_AFTER

      retry_after || Util.backoff(attempt)
    end

    def pause(seconds)
      sleep(seconds) if seconds.positive?
    end

    def parse(raw, binary)
      response = Response.new(raw.status, raw.headers)
      return [raw.body, response] if binary
      return [nil, response] if raw.body.strip.empty?

      [JSON.parse(raw.body), response]
    rescue JSON::ParserError
      raise APIError.new(
        "The API answered with a body that is not JSON.",
        status_code: raw.status, request_id: response.request_id, headers: raw.headers
      )
    end

    def api_error(raw)
      body = begin
        JSON.parse(raw.body)
      rescue JSON::ParserError
        nil
      end
      request_id = raw.headers["x-request-id"] || raw.headers["x-vercel-id"]
      klass = APIError.for_status(raw.status)
      if body.is_a?(Hash) && body["name"].is_a?(String) && body["message"].is_a?(String)
        # The status code is the HTTP status: the body's copy is not trusted (mocks and proxies get it wrong).
        klass.new(body["message"], name: body["name"], status_code: raw.status, request_id: request_id,
                                   headers: raw.headers)
      else
        klass.new("The API answered #{raw.status} without an error body.",
                  name: "unknown_error", status_code: raw.status, request_id: request_id, headers: raw.headers)
      end
    end
  end
end
