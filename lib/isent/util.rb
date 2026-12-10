# frozen_string_literal: true

require "securerandom"
require "time"

module Isent
  # Small helpers shared by the client, the resources and the tests.
  module Util
    module_function

    # A UUID v7 (RFC 9562): 48 bits of Unix milliseconds, then random bits. The default Idempotency-Key.
    def uuid_v7(now_ms = Process.clock_gettime(Process::CLOCK_REALTIME, :millisecond))
      bytes = SecureRandom.random_bytes(16).bytes
      6.times { |i| bytes[i] = (now_ms >> (8 * (5 - i))) & 0xff }
      bytes[6] = 0x70 | (bytes[6] & 0x0f)
      bytes[8] = 0x80 | (bytes[8] & 0x3f)
      hex = bytes.pack("C*").unpack1("H*")
      "#{hex[0, 8]}-#{hex[8, 4]}-#{hex[12, 4]}-#{hex[16, 4]}-#{hex[20, 12]}"
    end

    # A path segment, percent-encoded like encodeURIComponent, except that `@` and `+` stay readable
    # (contacts and suppressions are addressed by email). `.` and `..` are refused: a URL resolver would turn them
    # into another endpoint.
    def encode_path(segment)
      value = segment.to_s
      raise ArgumentError, "a path parameter must not be blank" if value.strip.empty?
      raise ArgumentError, "#{value.inspect} is not a valid id" if [".", ".."].include?(value)

      value.b.gsub(/[^A-Za-z0-9\-_.!~*'()@+]/n) { |c| format("%%%02X", c.ord) }
    end

    # `retry-after` in seconds, from delta seconds or an HTTP date; nil when absent or unreadable.
    def parse_retry_after(value, now = Time.now)
      return nil if value.nil?

      text = value.to_s.strip
      return nil if text.empty?
      return [Float(text), 0.0].max if text.match?(/\A\d+(?:\.\d+)?\z/)

      [Time.httpdate(text) - now, 0.0].max
    rescue ArgumentError
      nil
    end

    BACKOFF_BASE = 0.5
    BACKOFF_CAP = 8.0

    # Full jitter: a random wait below 0.5 s, 1 s, 2 s, ... capped at 8 s.
    def backoff(attempt, random = Random)
      random.rand * [BACKOFF_CAP, BACKOFF_BASE * (2**attempt)].min
    end

    def blank?(value)
      value.nil? || value.to_s.strip.empty?
    end

    def lowercase_keys(hash)
      return {} if hash.nil?

      hash.each_with_object({}) { |(key, value), out| out[key.to_s.downcase] = value.to_s }
    end
  end
end
