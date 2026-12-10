# frozen_string_literal: true

module Isent
  # The HTTP answer behind a result: its status and headers (lowercased). Every object a method returns carries it
  # as `last_response`.
  #
  #   email = client.emails.send(...)
  #   email.last_response.idempotent_replayed?   # => false
  #   email.last_response.rate_limit.remaining   # => 9
  #   email.last_response.headers["ratelimit-reset"]
  class Response
    # The `ratelimit-*` headers as integers (nil when absent).
    RateLimit = Struct.new(:limit, :remaining, :reset, keyword_init: true)

    attr_reader :status, :headers

    def initialize(status, headers)
      @status = status
      @headers = headers.freeze
    end

    # The platform request id (`x-request-id`, else `x-vercel-id`), for support.
    def request_id
      headers["x-request-id"] || headers["x-vercel-id"]
    end

    # True when the API answered a repeated Idempotency-Key with the first response.
    def idempotent_replayed?
      headers["idempotent-replayed"] == "true"
    end

    def rate_limit
      RateLimit.new(
        limit: integer(headers["ratelimit-limit"]),
        remaining: integer(headers["ratelimit-remaining"]),
        reset: integer(headers["ratelimit-reset"])
      )
    end

    def inspect
      "#<#{self.class.name} status=#{status}>"
    end

    private

    def integer(value)
      Integer(value, 10) if value
    rescue ArgumentError
      nil
    end
  end
end
