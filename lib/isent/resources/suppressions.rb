# frozen_string_literal: true

module Isent
  module Resources
    # `client.suppressions`: addresses isent does not send to.
    class Suppressions < Resource
      LIST_PARAMS = %i[reason search limit after].freeze
      CREATE_PARAMS = %i[email detail].freeze

      # One page of suppressed addresses, newest first. `GET /suppressions`
      def list(request_options: nil, **query)
        request(:get, "/suppressions", Models::SuppressionList, query: permit(query, LIST_PARAMS),
                                                                request_options: request_options)
      end

      # Every matching suppression, fetching pages as you go: a lazy Enumerator (or, with a block, each one).
      def iterate(request_options: nil, **query, &)
        paginate("/suppressions", Models::SuppressionList, permit(query, LIST_PARAMS), request_options, &)
      end

      # Suppresses an address: 201 when new, 200 with the existing entry when already listed. `POST /suppressions`
      def create(request_options: nil, **body)
        request(:post, "/suppressions", Models::Suppression, body: permit(body, CREATE_PARAMS, required: %i[email]),
                                                             request_options: request_options)
      end

      # By address or id; isent can send to it again. Complaint suppressions cannot be removed: they raise a 409
      # (conflict). `DELETE /suppressions/{email}`
      def delete(email_or_id, request_options: nil)
        request(:delete, path("suppressions", email_or_id), Models::DeletedSuppression,
                request_options: request_options)
      end
    end
  end
end
