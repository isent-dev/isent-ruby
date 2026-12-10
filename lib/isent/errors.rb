# frozen_string_literal: true

module Isent
  # Every failure the SDK raises. Branch on {#name} (or on the subclass), not on the message.
  #
  # * API errors carry the API's error name (`validation_error`, `not_found`, `rate_limit_exceeded`, ...; a name this
  #   version does not know yet is kept as is), the HTTP status, the request id and the response headers.
  # * Client errors have one of the SDK's own names: `missing_api_key`, `network_error`, `timeout`,
  #   `invalid_attachment` and `unknown_error` (an answer that is not the API's JSON error body).
  #
  #   Isent::Error
  #   +-- Isent::MissingApiKeyError        missing_api_key
  #   +-- Isent::ConnectionError           network_error
  #   |   +-- Isent::TimeoutError          timeout
  #   +-- Isent::InvalidAttachmentError    invalid_attachment
  #   +-- Isent::WebhookVerificationError  the reason, e.g. invalid_signature
  #   +-- Isent::APIError                  any HTTP error answer
  #       +-- Isent::ClientError           4xx
  #       |   +-- BadRequestError (400), AuthenticationError (401), PermissionDeniedError (403), NotFoundError (404),
  #       |       ConflictError (409), PayloadTooLargeError (413), UnprocessableEntityError (422),
  #       |       RateLimitError (429)
  #       +-- Isent::ServerError           5xx
  class Error < StandardError
    # The error name: the API's (the `ApiError` enum of the OpenAPI document) or the client's.
    attr_reader :name
    # The HTTP status, or nil when no response arrived.
    attr_reader :status_code
    # The request id from the response headers (`x-request-id`, else `x-vercel-id`), for support.
    attr_reader :request_id
    # The response headers, lowercased; empty when no response arrived.
    attr_reader :headers

    def self.default_name
      "unknown_error"
    end

    def initialize(message = nil, name: nil, status_code: nil, request_id: nil, headers: nil)
      super(message)
      @name = name || self.class.default_name
      @status_code = status_code
      @request_id = request_id
      @headers = (headers || {}).freeze
    end

    def to_h
      { name: name, status_code: status_code, message: message, request_id: request_id }
    end
  end

  # No API key was passed and ISENT_API_KEY is not set.
  class MissingApiKeyError < Error
    def self.default_name
      "missing_api_key"
    end
  end

  # The request could not be sent or the connection dropped.
  class ConnectionError < Error
    def self.default_name
      "network_error"
    end
  end

  # No complete answer within the timeout.
  class TimeoutError < ConnectionError
    def self.default_name
      "timeout"
    end
  end

  # An attachment could not be read, downloaded or encoded.
  class InvalidAttachmentError < Error
    def self.default_name
      "invalid_attachment"
    end
  end

  # The API answered with an error status.
  class APIError < Error
    # The error class for an HTTP status.
    def self.for_status(status)
      STATUS_CLASSES.fetch(status) do
        if status >= 500 then ServerError
        elsif status >= 400 then ClientError
        else APIError
        end
      end
    end
  end

  class ClientError < APIError; end
  class ServerError < APIError; end
  class BadRequestError < ClientError; end
  class AuthenticationError < ClientError; end
  class PermissionDeniedError < ClientError; end
  class NotFoundError < ClientError; end
  class ConflictError < ClientError; end
  class PayloadTooLargeError < ClientError; end
  class UnprocessableEntityError < ClientError; end
  class RateLimitError < ClientError; end

  class APIError
    STATUS_CLASSES = {
      400 => BadRequestError,
      401 => AuthenticationError,
      403 => PermissionDeniedError,
      404 => NotFoundError,
      409 => ConflictError,
      413 => PayloadTooLargeError,
      422 => UnprocessableEntityError,
      429 => RateLimitError
    }.freeze
  end

  # A webhook request that did not verify. {#reason} (also {#name}) says why: `missing_headers`, `invalid_timestamp`,
  # `timestamp_too_old`, `timestamp_too_new`, `invalid_secret`, `invalid_signature` or `invalid_payload`.
  class WebhookVerificationError < Error
    def initialize(reason, message)
      super(message, name: reason)
    end

    def reason
      name
    end
  end
end
