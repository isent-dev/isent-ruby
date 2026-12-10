# frozen_string_literal: true

module Isent
  module Resources
    # `client.contacts`: your audience. Contacts are addressed by id or email address.
    class Contacts < Resource
      LIST_PARAMS = %i[search segment_id limit after].freeze
      CREATE_PARAMS = %i[email first_name last_name unsubscribed properties topics segment_ids].freeze
      UPDATE_PARAMS = %i[first_name last_name unsubscribed properties topics].freeze

      # `client.contacts.topics`: a contact's topic subscriptions.
      attr_reader :topics

      def initialize(requester)
        super
        @topics = ContactTopics.new(requester)
      end

      # One page of contacts, newest first. `GET /contacts`
      def list(request_options: nil, **query)
        request(:get, "/contacts", Models::ContactList, query: permit(query, LIST_PARAMS),
                                                        request_options: request_options)
      end

      # Every matching contact, fetching pages as you go: a lazy Enumerator (or, with a block, each one).
      def iterate(request_options: nil, **query, &)
        paginate("/contacts", Models::ContactList, permit(query, LIST_PARAMS), request_options, &)
      end

      # `properties` (your own data) is sent with its keys as given. `POST /contacts`
      def create(request_options: nil, **body)
        request(:post, "/contacts", Models::Contact, body: permit(body, CREATE_PARAMS, required: %i[email]),
                                                     request_options: request_options)
      end

      # By id or email address. `GET /contacts/{id}`
      def get(id_or_email, request_options: nil)
        request(:get, path("contacts", id_or_email), Models::Contact, request_options: request_options)
      end

      # Properties are merged into the stored ones. `PATCH /contacts/{id}`
      def update(id_or_email, request_options: nil, **body)
        request(:patch, path("contacts", id_or_email), Models::Contact, body: permit(body, UPDATE_PARAMS),
                                                                        request_options: request_options)
      end

      # `DELETE /contacts/{id}`
      def delete(id_or_email, request_options: nil)
        request(:delete, path("contacts", id_or_email), Models::DeletedObject, request_options: request_options)
      end
    end

    # `client.contacts.topics`
    class ContactTopics < Resource
      # The contact's subscription to every topic. `GET /contacts/{id}/topics`
      def list(id_or_email, request_options: nil)
        request(:get, path("contacts", id_or_email, "topics"), Models::ContactTopicList,
                request_options: request_options)
      end

      # Subscribes or unsubscribes: `[{ id: "top_1", subscribed: false }]`. Answers the subscriptions after the
      # change. `PATCH /contacts/{id}/topics`
      def update(id_or_email, topics, request_options: nil)
        raise ArgumentError, "topics must be an Array of Hashes" unless topics.is_a?(Array) && topics.all?(Hash)

        request(:patch, path("contacts", id_or_email, "topics"), Models::ContactTopicList,
                body: topics, request_options: request_options)
      end
    end
  end
end
