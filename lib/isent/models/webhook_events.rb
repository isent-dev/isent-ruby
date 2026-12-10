# frozen_string_literal: true

module Isent
  # The API's objects (see common.rb).
  module Models
    # A webhook event: `type`, `created_at` and `data`. {Isent::Webhooks.verify} returns the subclass for the event's
    # type (`EmailDeliveredEvent`, `DomainCreatedEvent`, ...), or this class, with `data` as a Hash, for a type this
    # version does not know yet.
    class WebhookEvent < Model
      TYPES = {} # rubocop:disable Style/MutableConstant -- filled in below, then frozen

      attribute :type
      attribute :created_at
      attribute :data, :map

      # The event class for a parsed payload, chosen by `type`.
      def self.parse(payload)
        TYPES.fetch(payload["type"], WebhookEvent).new(payload)
      end

      # @api private
      def self.event_type(type)
        TYPES[type] = self
      end
    end

    # The report behind an `email.*` event, as the mail transport sent it: the fields depend on the event (keys are
    # camelCase on the wire, `report["bounceType"]`; the methods are snake_case, `report.bounce_type`).
    class EmailEventReport < Model
      # email.delivered
      attribute :smtp_response, wire: "smtpResponse"
      # email.delivered, email.delivery_delayed, email.bounced, email.complained
      attribute :recipients
      # email.delivery_delayed
      attribute :delay_type, wire: "delayType"
      attribute :expires_at, wire: "expiresAt"
      # email.delivery_delayed, email.bounced
      attribute :bounce_type, wire: "bounceType"
      attribute :bounce_sub_type, wire: "bounceSubType"
      attribute :diagnostic
      # email.complained
      attribute :feedback_type, wire: "feedbackType"
      # email.opened, email.clicked
      attribute :user_agent, wire: "userAgent"
      attribute :ip_address, wire: "ipAddress"
      # email.clicked
      attribute :link
      # email.failed
      attribute :reason
    end

    # The email an `email.*` event (other than `email.received`) is about, and the report (`event`).
    class EmailEventData < Model
      attribute :email_id
      attribute :from
      attribute :to
      attribute :subject
      attribute :tags, [EmailTag]
      attribute :broadcast_id
      attribute :created_at
      # email.scheduled
      attribute :scheduled_at
      # email.suppressed
      attribute :recipients
      # email.failed
      attribute :reason
      attribute :event, EmailEventReport
    end

    # An attachment of a received email.
    class ReceivedAttachment < Model
      attribute :filename
      attribute :content_type
      attribute :size
    end

    # A received email.
    class EmailReceivedEventData < Model
      attribute :email_id
      attribute :inbox_id
      attribute :thread_id
      attribute :from
      attribute :to
      attribute :cc
      attribute :subject
      attribute :message_id
      attribute :attachments, [ReceivedAttachment]
      attribute :created_at
    end

    # `email.sent`
    class EmailSentEvent < WebhookEvent
      event_type "email.sent"
      attribute :data, EmailEventData
    end

    # `email.delivered`
    class EmailDeliveredEvent < WebhookEvent
      event_type "email.delivered"
      attribute :data, EmailEventData
    end

    # `email.delivery_delayed`
    class EmailDeliveryDelayedEvent < WebhookEvent
      event_type "email.delivery_delayed"
      attribute :data, EmailEventData
    end

    # `email.bounced`
    class EmailBouncedEvent < WebhookEvent
      event_type "email.bounced"
      attribute :data, EmailEventData
    end

    # `email.complained`
    class EmailComplainedEvent < WebhookEvent
      event_type "email.complained"
      attribute :data, EmailEventData
    end

    # `email.opened`
    class EmailOpenedEvent < WebhookEvent
      event_type "email.opened"
      attribute :data, EmailEventData
    end

    # `email.clicked`
    class EmailClickedEvent < WebhookEvent
      event_type "email.clicked"
      attribute :data, EmailEventData
    end

    # `email.suppressed`
    class EmailSuppressedEvent < WebhookEvent
      event_type "email.suppressed"
      attribute :data, EmailEventData
    end

    # `email.received`
    class EmailReceivedEvent < WebhookEvent
      event_type "email.received"
      attribute :data, EmailReceivedEventData
    end

    # `email.scheduled`
    class EmailScheduledEvent < WebhookEvent
      event_type "email.scheduled"
      attribute :data, EmailEventData
    end

    # `email.failed`
    class EmailFailedEvent < WebhookEvent
      event_type "email.failed"
      attribute :data, EmailEventData
    end

    # `domain.created`
    class DomainCreatedEvent < WebhookEvent
      event_type "domain.created"
      attribute :data, Domain
    end

    # `domain.updated`
    class DomainUpdatedEvent < WebhookEvent
      event_type "domain.updated"
      attribute :data, Domain
    end

    # `domain.deleted`
    class DomainDeletedEvent < WebhookEvent
      event_type "domain.deleted"
      attribute :data, Domain
    end

    # `contact.created`
    class ContactCreatedEvent < WebhookEvent
      event_type "contact.created"
      attribute :data, Contact
    end

    # `contact.updated`
    class ContactUpdatedEvent < WebhookEvent
      event_type "contact.updated"
      attribute :data, Contact
    end

    # `contact.deleted`
    class ContactDeletedEvent < WebhookEvent
      event_type "contact.deleted"
      attribute :data, Contact
    end

    WebhookEvent::TYPES.freeze
  end
end
