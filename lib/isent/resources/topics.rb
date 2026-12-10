# frozen_string_literal: true

module Isent
  module Resources
    # `client.topics`: subscription topics.
    class Topics < Resource
      CREATE_PARAMS = %i[name description default_subscription visibility].freeze
      UPDATE_PARAMS = %i[name description default_subscription visibility].freeze

      # Every topic, oldest first. `GET /topics`
      def list(request_options: nil)
        request(:get, "/topics", Models::TopicList, request_options: request_options)
      end

      # `POST /topics`
      def create(request_options: nil, **body)
        request(:post, "/topics", Models::Topic, body: permit(body, CREATE_PARAMS, required: %i[name]),
                                                 request_options: request_options)
      end

      # `GET /topics/{id}`
      def get(id, request_options: nil)
        request(:get, path("topics", id), Models::Topic, request_options: request_options)
      end

      # `PATCH /topics/{id}`
      def update(id, request_options: nil, **body)
        request(:patch, path("topics", id), Models::Topic, body: permit(body, UPDATE_PARAMS),
                                                           request_options: request_options)
      end

      # `DELETE /topics/{id}`
      def delete(id, request_options: nil)
        request(:delete, path("topics", id), Models::DeletedObject, request_options: request_options)
      end
    end
  end
end
