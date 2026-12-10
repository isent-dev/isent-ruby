# frozen_string_literal: true

require "net/http"
require "openssl"
require "uri"
require "zlib"

module Isent
  # Sends one HTTP request with Net::HTTP (standard library only) and returns the raw answer. Retries, errors and
  # parsing live in {Isent::Requester}; pass your own object with the same `call` to {Isent::Client} to instrument or
  # replace the transport.
  class Transport
    # A raw answer: the status, lowercased headers and the body text.
    Result = Struct.new(:status, :headers, :body, keyword_init: true)

    # Raised when a body is longer than the `max_body_bytes` a caller asked for; reading stops there.
    class BodyTooLarge < StandardError; end

    METHODS = {
      get: Net::HTTP::Get,
      post: Net::HTTP::Post,
      patch: Net::HTTP::Patch,
      delete: Net::HTTP::Delete
    }.freeze

    # Raises {Isent::TimeoutError} when an open, read or write step takes longer than `timeout` seconds, and
    # {Isent::ConnectionError} when the connection fails. With `max_body_bytes`, a longer body raises
    # {BodyTooLarge} and is not read further.
    def call(method:, url:, headers:, body:, timeout:, max_body_bytes: nil)
      uri = URI.parse(url)
      request = METHODS.fetch(method).new(uri, headers)
      request.body = body if body
      result = nil
      connection(uri, timeout).start do |http|
        if max_body_bytes
          http.request(request) { |response| result = answer(response, read_capped(response, max_body_bytes)) }
        else
          result = answer(http.request(request))
        end
      end
      result
    rescue Timeout::Error => e
      raise Isent::TimeoutError, "No answer from #{uri&.host} within #{timeout} s (#{e.class})."
    rescue SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::ProtocolError, Net::HTTPBadResponse,
           Net::HTTPHeaderSyntaxError, Zlib::Error => e
      raise Isent::ConnectionError, "The request failed: #{e.message} (#{e.class})."
    end

    private

    def connection(uri, timeout)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = timeout
      http.read_timeout = timeout
      http.write_timeout = timeout
      # Retries are the requester's job: Net::HTTP would otherwise repeat an idempotent request on its own.
      http.max_retries = 0
      http
    end

    def answer(response, body = response.body.to_s)
      headers = {}
      response.each_header { |key, value| headers[key.downcase] = value }
      Result.new(status: response.code.to_i, headers: headers, body: body)
    end

    # The body, read in chunks up to `limit` bytes (after decompression). A declared length is trusted only when the
    # body is not compressed, where it is the length read.
    def read_capped(response, limit)
      declared = response["content-length"]
      if declared && response["content-encoding"].nil? && declared.to_i > limit
        raise BodyTooLarge, "The body is #{declared} bytes, over #{limit}."
      end

      body = +""
      response.read_body do |chunk|
        raise BodyTooLarge, "The body is over #{limit} bytes." if body.bytesize + chunk.bytesize > limit

        body << chunk
      end
      body.force_encoding(Encoding::BINARY)
    end
  end
end
