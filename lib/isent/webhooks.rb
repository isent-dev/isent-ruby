# frozen_string_literal: true

require "json"
require "openssl"

module Isent
  # Webhook verification (Standard Webhooks).
  #
  #   event = Isent::Webhooks.verify(
  #     payload: request.raw_post,               # the raw body, exactly as received
  #     headers: request.headers,                # a Hash (any letter case), a Rack env or Rails' request.headers
  #     secret: ENV.fetch("ISENT_WEBHOOK_SECRET") # whsec_...
  #   )
  #   case event
  #   when Isent::Models::EmailBouncedEvent then suppress(event.data.to)
  #   end
  #
  # Raises {Isent::WebhookVerificationError} (with a `reason`) when the headers are missing, the timestamp is more
  # than `tolerance` seconds away from now, or no `v1` signature matches.
  module Webhooks
    DEFAULT_TOLERANCE = 300
    SECRET_PREFIX = "whsec_"

    module_function

    # Verifies a webhook request and returns its event: an {Isent::Models::WebhookEvent} subclass chosen by `type`.
    # `now` (a Time or Unix seconds) replaces the clock, for tests.
    def verify(payload:, headers:, secret:, tolerance: DEFAULT_TOLERANCE, now: nil)
      id, timestamp, signatures = required_headers(headers)
      check_timestamp(timestamp, tolerance, now)
      expected = hmac(secret_bytes(secret), id, timestamp, payload)
      raise_unless_signed(signatures, expected)
      parse(payload)
    end

    # The `webhook-signature` value (`v1,<base64>`) for a payload: for your tests, or to sign your own events.
    def sign(id:, timestamp:, payload:, secret:)
      "v1,#{[hmac(secret_bytes(secret), id.to_s, timestamp.to_i.to_s, payload)].pack("m0")}"
    end

    # The headers for a signed payload (`webhook-id`, `webhook-timestamp`, `webhook-signature`), for your tests.
    def headers_for(id:, payload:, secret:, timestamp: Time.now.to_i)
      {
        "webhook-id" => id.to_s,
        "webhook-timestamp" => timestamp.to_i.to_s,
        "webhook-signature" => sign(id: id, timestamp: timestamp, payload: payload, secret: secret)
      }
    end

    def list_values(raw)
      return [] if raw.nil?

      raw.is_a?(Array) ? raw.compact.map(&:to_s) : [raw.to_s]
    end
    private_class_method :list_values

    def pair_values(headers, name)
      out = []
      headers.each_pair do |key, value|
        out.concat(list_values(value)) if normalize(key) == name
      end
      out
    end
    private_class_method :pair_values

    def header_values(headers, name)
      if headers.respond_to?(:each_pair)
        found = pair_values(headers, name)
        return found unless found.empty?
      end
      headers.respond_to?(:[]) ? list_values(headers[name]) : []
    end
    private_class_method :header_values

    # A header from a Hash in any letter case, a Rack env (`HTTP_WEBHOOK_ID`) or an object with `[]`
    # (ActionDispatch::Http::Headers). Several values are joined with spaces.
    # @api private
    def header(headers, name)
      vals = header_values(headers, name)
      vals.empty? ? nil : vals.join(" ")
    end

    def normalize(key)
      key.to_s.downcase.tr("_", "-").delete_prefix("http-")
    end
    private_class_method :normalize

    def single_header(headers, name, dup_reason)
      vals = header_values(headers, name)
      bad = vals.length > 1 || (name == "webhook-id" && vals.first.to_s.match?(/[,\s]/))
      raise WebhookVerificationError.new(dup_reason, "#{name} must not appear more than once.") if bad

      vals.first.to_s
    end
    private_class_method :single_header

    def required_headers(headers)
      id = single_header(headers, "webhook-id", "invalid_signature")
      timestamp = single_header(headers, "webhook-timestamp", "invalid_timestamp")
      signature = header(headers, "webhook-signature").to_s.strip
      if id.empty? || timestamp.empty? || signature.empty?
        raise WebhookVerificationError.new(
          "missing_headers", "webhook-id, webhook-timestamp and webhook-signature are required."
        )
      end

      [id, timestamp, split_signatures(signature)]
    end
    private_class_method :required_headers

    def split_signatures(signature)
      segments = signature.split(",", -1)
      return signature.split if segments.length < 3

      rebuilt = +segments[0]
      prev_sep = false
      (0...(segments.length - 1)).each do |idx|
        sep = !prev_sep && separator_comma?(segments, idx)
        rebuilt << (sep ? " " : ",") << segments[idx + 1]
        prev_sep = sep
      end
      rebuilt.split
    end
    private_class_method :split_signatures

    def separator_comma?(segments, idx)
      return false unless idx.positive? && idx + 1 < segments.length - 1

      curr = segments[idx].rstrip
      segments[idx - 1].match?(/[A-Za-z0-9]\z/) && !curr.empty? && !curr.match?(/\s/) &&
        segments[idx + 1].lstrip.match?(/\A[A-Za-z0-9]+\z/)
    end
    private_class_method :separator_comma?

    def check_timestamp(timestamp, tolerance, now)
      unless timestamp.match?(/\A\d+\z/)
        raise WebhookVerificationError.new("invalid_timestamp", "webhook-timestamp is not Unix seconds.")
      end

      age = (now || Time.now).to_i - Integer(timestamp, 10)
      if age > tolerance
        raise WebhookVerificationError.new("timestamp_too_old",
                                           "The webhook is #{age} s old; the tolerance is #{tolerance} s.")
      end
      return unless -age > tolerance

      raise WebhookVerificationError.new("timestamp_too_new",
                                         "The webhook is #{-age} s in the future; the tolerance is #{tolerance} s.")
    end
    private_class_method :check_timestamp

    def secret_bytes(secret)
      bytes = begin
        secret.to_s.delete_prefix(SECRET_PREFIX).unpack1("m0")
      rescue ArgumentError
        nil
      end
      return bytes if bytes && !bytes.empty?

      raise WebhookVerificationError.new("invalid_secret",
                                         "The signing secret is not a whsec_ secret (base64 after the prefix).")
    end
    private_class_method :secret_bytes

    def hmac(key, id, timestamp, payload)
      OpenSSL::HMAC.digest("SHA256", key, "#{id}.#{timestamp}.".b + payload.to_s.b)
    end
    private_class_method :hmac

    def raise_unless_signed(signatures, expected)
      matched = signatures.count do |entry|
        version, value = entry.split(",", 2)
        next false unless version == "v1" && value

        candidate = begin
          value.unpack1("m0")
        rescue ArgumentError
          next false
        end
        candidate.bytesize == expected.bytesize && OpenSSL.fixed_length_secure_compare(candidate, expected)
      end
      return if matched.positive?

      raise WebhookVerificationError.new("invalid_signature",
                                         "No v1 signature in webhook-signature matches the payload.")
    end
    private_class_method :raise_unless_signed

    def parse(payload)
      event = JSON.parse(payload.to_s.dup.force_encoding(Encoding::UTF_8))
      unless event.is_a?(Hash) && event["type"].is_a?(String)
        raise WebhookVerificationError.new("invalid_payload",
                                           "The payload is not an event ({ type, created_at, data }).")
      end

      Models::WebhookEvent.parse(event)
    rescue JSON::ParserError
      raise WebhookVerificationError.new("invalid_payload", "The payload is not JSON.")
    end
    private_class_method :parse
  end
end
