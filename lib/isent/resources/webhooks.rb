# frozen_string_literal: true

module Isent
  module Resources
    # `client.webhooks`: webhook endpoints and their deliveries.
    class Webhooks < Resource
      CREATE_PARAMS = %i[url events description].freeze
      UPDATE_PARAMS = %i[url events description status].freeze
      TEST_PARAMS = %i[event].freeze

      # `client.webhooks.deliveries`
      attr_reader :deliveries

      def initialize(requester)
        super
        @deliveries = WebhookDeliveries.new(requester)
      end

      # Every endpoint, oldest first. `GET /webhooks`
      def list(request_options: nil)
        request(:get, "/webhooks", Models::WebhookList, request_options: request_options)
      end

      # Creates an endpoint; the answer's `signing_secret` is shown only here. `POST /webhooks`
      def create(request_options: nil, **body)
        request(:post, "/webhooks", Models::WebhookWithSecret,
                body: permit(body, CREATE_PARAMS, required: %i[url events]), request_options: request_options)
      end

      # Without the secret. `GET /webhooks/{id}`
      def get(id, request_options: nil)
        request(:get, path("webhooks", id), Models::Webhook, request_options: request_options)
      end

      # `nil` clears `description`. `PATCH /webhooks/{id}`
      def update(id, request_options: nil, **body)
        request(:patch, path("webhooks", id), Models::Webhook, body: permit(body, UPDATE_PARAMS),
                                                               request_options: request_options)
      end

      # `DELETE /webhooks/{id}`
      def delete(id, request_options: nil)
        request(:delete, path("webhooks", id), Models::DeletedObject, request_options: request_options)
      end

      # A new signing secret; the old one stops working at once. `POST /webhooks/{id}/rotate-secret`
      def rotate_secret(id, request_options: nil)
        request(:post, path("webhooks", id, "rotate-secret"), Models::WebhookWithSecret,
                request_options: request_options)
      end

      # Sends one signed sample event right away without retries or affecting endpoint failure status.
      # `POST /webhooks/{id}/test`
      def test(id, request_options: nil, **body)
        request(:post, path("webhooks", id, "test"), Models::WebhookDelivery, body: permit(body, TEST_PARAMS),
                                                                              request_options: request_options)
      end

      # Verifies a webhook request and returns its event: the same as {Isent::Webhooks.verify}.
      def verify(payload:, headers:, secret:, tolerance: Isent::Webhooks::DEFAULT_TOLERANCE, now: nil)
        Isent::Webhooks.verify(payload: payload, headers: headers, secret: secret, tolerance: tolerance, now: now)
      end
    end

    # `client.webhooks.deliveries`
    class WebhookDeliveries < Resource
      LIST_PARAMS = %i[limit after].freeze

      # One page of an endpoint's deliveries, newest first. `GET /webhooks/{id}/deliveries`
      def list(webhook_id, request_options: nil, **query)
        request(:get, path("webhooks", webhook_id, "deliveries"), Models::WebhookDeliveryList,
                query: permit(query, LIST_PARAMS), request_options: request_options)
      end

      # Every delivery of an endpoint, fetching pages as you go: a lazy Enumerator (or, with a block, each one).
      def iterate(webhook_id, request_options: nil, **query, &)
        paginate(path("webhooks", webhook_id, "deliveries"), Models::WebhookDeliveryList,
                 permit(query, LIST_PARAMS), request_options, &)
      end

      # Sends the same event again (same webhook-id) as a new delivery, tried once right away.
      # `POST /webhooks/{id}/deliveries/{deliveryId}/replay`
      def replay(webhook_id, delivery_id, request_options: nil)
        request(:post, path("webhooks", webhook_id, "deliveries", delivery_id, "replay"), Models::WebhookDelivery,
                request_options: request_options)
      end
    end
  end
end
