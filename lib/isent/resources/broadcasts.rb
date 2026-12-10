# frozen_string_literal: true

module Isent
  module Resources
    # `client.broadcasts`: emails to a segment.
    class Broadcasts < Resource
      LIST_PARAMS = %i[limit after].freeze
      CREATE_PARAMS = %i[name segment_id topic_id template_id from reply_to subject preview_text html text].freeze
      UPDATE_PARAMS = CREATE_PARAMS
      SEND_PARAMS = %i[scheduled_at].freeze

      # One page of broadcasts, newest first. `GET /broadcasts`
      def list(request_options: nil, **query)
        request(:get, "/broadcasts", Models::BroadcastList, query: permit(query, LIST_PARAMS),
                                                            request_options: request_options)
      end

      # Every broadcast, fetching pages as you go: a lazy Enumerator (or, with a block, each one).
      def iterate(request_options: nil, **query, &)
        paginate("/broadcasts", Models::BroadcastList, permit(query, LIST_PARAMS), request_options, &)
      end

      # Creates a draft. `POST /broadcasts`
      def create(request_options: nil, **body)
        request(:post, "/broadcasts", Models::Broadcast, body: permit(body, CREATE_PARAMS, required: %i[name]),
                                                         request_options: request_options)
      end

      # `GET /broadcasts/{id}`
      def get(id, request_options: nil)
        request(:get, path("broadcasts", id), Models::Broadcast, request_options: request_options)
      end

      # Drafts only; `nil` clears `segment_id` (every contact), `topic_id`, `template_id`, `from`, `reply_to`,
      # `preview_text`, `html` and `text`. `PATCH /broadcasts/{id}`
      def update(id, request_options: nil, **body)
        request(:patch, path("broadcasts", id), Models::Broadcast, body: permit(body, UPDATE_PARAMS),
                                                                   request_options: request_options)
      end

      # Draft or canceled broadcasts only. `DELETE /broadcasts/{id}`
      def delete(id, request_options: nil)
        request(:delete, path("broadcasts", id), Models::DeletedObject, request_options: request_options)
      end

      # Sends a draft now, or at `scheduled_at`. `POST /broadcasts/{id}/send`
      #
      # As with {Emails#send}, a call with the name of a method of this object (`broadcasts.send(:list)`) is forwarded
      # to `__send__`. Any other Symbol is taken as the id, so `send(:bc_123)` (what rubocop-performance's
      # Performance/StringIdentifierArgument turns `send("bc_123")` into) still sends the broadcast.
      def send(*args, **fields, &)
        return __send__(*args, **fields, &) if args.first.is_a?(Symbol) && respond_to?(args.first, true)
        raise ArgumentError, "wrong number of arguments (given #{args.size}, expected 1)" unless args.size == 1

        send_broadcast(args.first.to_s, **fields)
      end

      # The same as {#send}, under a name that does not shadow Object#send.
      def send_broadcast(id, request_options: nil, **fields)
        request(:post, path("broadcasts", id, "send"), Models::Broadcast, body: permit(fields, SEND_PARAMS),
                                                                          request_options: request_options)
      end

      # Cancels a scheduled, held or sending broadcast. `POST /broadcasts/{id}/cancel`
      def cancel(id, request_options: nil)
        request(:post, path("broadcasts", id, "cancel"), Models::Broadcast, request_options: request_options)
      end
    end
  end
end
