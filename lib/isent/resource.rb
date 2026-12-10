# frozen_string_literal: true

module Isent
  # The base of every resource (`client.emails`, `client.domains`, ...).
  #
  # Every method takes its parameters as keyword arguments named as in the API (snake_case), and per-call options as
  # `request_options:` (`timeout:` seconds, `max_retries:`, `headers:` and, for emails.send, emails.batch and
  # events.send, `idempotency_key:`). A keyword the operation does not take raises ArgumentError. `nil` is sent as
  # JSON null (to clear a field); leave a keyword out to leave the field alone.
  class Resource
    def initialize(requester)
      @requester = requester
    end

    def inspect
      "#<#{self.class.name}>"
    end

    private

    # Sends a request and returns `model` built from the answer, with its `last_response`.
    def request(method, path, model, query: nil, body: nil, idempotent: false, request_options: nil)
      options = Requester.options(request_options)
      data, response = @requester.request(method, path, query: query, body: body, idempotent: idempotent,
                                                        options: options)
      model.build(data, response)
    end

    # Checks keyword arguments against the operation's parameters.
    def permit(given, allowed, required: [])
      unknown = given.keys - allowed
      if unknown.any?
        raise ArgumentError,
              "unknown keyword#{"s" if unknown.size > 1}: #{unknown.map(&:inspect).join(", ")}"
      end

      missing = required - given.keys
      if missing.any?
        raise ArgumentError,
              "missing keyword#{"s" if missing.size > 1}: #{missing.map(&:inspect).join(", ")}"
      end

      given
    end

    # "/emails/em_1" from "emails", "em_1": every dynamic segment is percent-encoded.
    def path(resource, *segments)
      "/#{([resource] + segments.map { |segment| Util.encode_path(segment) }).join("/")}"
    end

    # Every item from `query[:after]` on, page by page, as a lazy Enumerator; with a block, yields each item.
    def paginate(path, list, query, request_options, &block)
      enumerator = Enumerator.new do |yielder|
        cursor = query[:after]
        loop do
          page = request(:get, path, list, query: query.merge(after: cursor), request_options: request_options)
          page.data.each { |item| yielder << item }
          break if !page.has_more? || page.data.empty?

          cursor = page.data.last.id
        end
      end.lazy
      return enumerator unless block

      enumerator.each(&block)
      nil
    end
  end
end
