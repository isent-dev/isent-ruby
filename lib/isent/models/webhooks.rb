# frozen_string_literal: true

module Isent
  module Models
    # A webhook endpoint.
    class Webhook < Model
      attribute :object
      attribute :id
      attribute :url
      attribute :description
      attribute :events
      attribute :status
      attribute :failing_since
      attribute :created_at
    end

    WebhookList = List.of(Webhook)

    # A webhook endpoint with its signing secret, returned only on create and rotate-secret.
    class WebhookWithSecret < Webhook
      attribute :signing_secret, secret: true
    end

    # One delivery of an event to an endpoint. `payload` is the event as sent (a Hash with string keys).
    class WebhookDelivery < Model
      attribute :object
      attribute :id
      attribute :webhook_id
      attribute :event_id
      attribute :event_type
      attribute :status
      attribute :attempt
      attribute :response_status
      attribute :response_body
      attribute :duration_ms
      attribute :next_attempt_at
      attribute :last_attempt_at
      attribute :created_at
      attribute :payload, :map
    end

    WebhookDeliveryList = List.of(WebhookDelivery)
  end
end
