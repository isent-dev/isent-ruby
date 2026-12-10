# frozen_string_literal: true

module IsentTest
  # Wraps a transport and records every request with its answer.
  class RecordingTransport
    Exchange = Struct.new(:verb, :url, :headers, :body, :timeout, :status, :response_headers, :response_body,
                          keyword_init: true) do
      def query
        URI.decode_www_form(URI.parse(url).query.to_s).to_h
      end

      def path
        URI.parse(url).path
      end

      def json
        body && JSON.parse(body)
      end
    end

    attr_reader :exchanges

    def initialize(inner = nil, &block)
      @inner = inner || block
      @exchanges = []
    end

    def call(method:, url:, headers:, body:, timeout:)
      exchange = Exchange.new(verb: method, url: url, headers: headers, body: body, timeout: timeout)
      @exchanges << exchange
      result = @inner.call(method: method, url: url, headers: headers, body: body, timeout: timeout)
      exchange.status = result.status
      exchange.response_headers = result.headers
      exchange.response_body = result.body
      result
    end

    def last
      exchanges.last
    end
  end
end
