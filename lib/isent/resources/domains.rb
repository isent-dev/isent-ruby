# frozen_string_literal: true

module Isent
  module Resources
    # `client.domains`: sending and receiving domains.
    class Domains < Resource
      CREATE_PARAMS = %i[name region return_path open_tracking click_tracking tls tracking_subdomain receiving].freeze
      UPDATE_PARAMS = %i[open_tracking click_tracking tls tracking_subdomain sending receiving ip_pool
                         dedicated_ip_id].freeze

      # Every domain, oldest first. `GET /domains`
      def list(request_options: nil)
        request(:get, "/domains", Models::DomainList, request_options: request_options)
      end

      # Adds a domain; the answer lists the DNS records to publish. `POST /domains`
      def create(request_options: nil, **body)
        request(:post, "/domains", Models::Domain, body: permit(body, CREATE_PARAMS, required: %i[name]),
                                                   request_options: request_options)
      end

      # `GET /domains/{id}`
      def get(id, request_options: nil)
        request(:get, path("domains", id), Models::Domain, request_options: request_options)
      end

      # `nil` removes `tracking_subdomain` and clears `dedicated_ip_id`. `PATCH /domains/{id}`
      def update(id, request_options: nil, **body)
        request(:patch, path("domains", id), Models::Domain, body: permit(body, UPDATE_PARAMS),
                                                             request_options: request_options)
      end

      # Removes a domain. Its queued and scheduled emails are canceled (status "canceled", with the reason in
      # `error`). `DELETE /domains/{id}`
      def delete(id, request_options: nil)
        request(:delete, path("domains", id), Models::DeletedObject, request_options: request_options)
      end

      # Checks the DNS records now. `POST /domains/{id}/verify`
      def verify(id, request_options: nil)
        request(:post, path("domains", id, "verify"), Models::Domain, request_options: request_options)
      end
    end
  end
end
