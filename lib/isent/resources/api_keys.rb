# frozen_string_literal: true

module Isent
  module Resources
    # `client.api_keys`: the team's API keys.
    class ApiKeys < Resource
      CREATE_PARAMS = %i[name permission domain_id mode].freeze

      # The keys that work now, without tokens: revoked and expired keys are left out. `GET /api-keys`
      def list(request_options: nil)
        request(:get, "/api-keys", Models::ApiKeyList, request_options: request_options)
      end

      # Creates a key; the answer's `token` is shown only here. `POST /api-keys`
      #
      # A key created with an API key is tied to it (`parent_key_id`): revoking that key revokes this one too, and it
      # expires when that key does (`expires_at`). To rotate a key, create the replacement in the dashboard or with a
      # key you keep. A team can hold 50 active keys; past that, this raises a 422 until a key is revoked.
      def create(request_options: nil, **body)
        request(:post, "/api-keys", Models::ApiKeyCreated, body: permit(body, CREATE_PARAMS, required: %i[name]),
                                                           request_options: request_options)
      end

      # Revokes a key: requests with it fail from now on. Keys created with it (their `parent_key_id`) are revoked
      # too, and the keys they created. `DELETE /api-keys/{id}`
      def delete(id, request_options: nil)
        request(:delete, path("api-keys", id), Models::DeletedObject, request_options: request_options)
      end
    end
  end
end
