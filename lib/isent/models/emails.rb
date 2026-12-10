# frozen_string_literal: true

module Isent
  module Models
    # An attachment's metadata (the content is not returned).
    class EmailAttachment < Model
      attribute :filename
      attribute :content_type, wire: "contentType"
      attribute :size
    end

    # A sent, scheduled or failed email, without its content.
    class Email < Model
      attribute :object
      attribute :id
      attribute :from
      attribute :to
      attribute :cc
      attribute :bcc
      attribute :reply_to
      attribute :subject
      attribute :tags, [EmailTag]
      attribute :attachments, [EmailAttachment]
      attribute :status
      attribute :last_event
      attribute :broadcast_id
      attribute :template_id
      attribute :created_at
      attribute :scheduled_at
      attribute :sent_at
      attribute :error
    end

    # One step in an email's life. `data` is the event's detail as recorded (a Hash with string keys).
    class EmailEvent < Model
      attribute :type
      attribute :occurred_at
      attribute :data, :map
    end

    # An email with its content and delivery events.
    class EmailDetail < Email
      attribute :html
      attribute :text
      attribute :events, [EmailEvent]
    end

    # The id of an accepted email.
    class SendEmailResponse < Model
      attribute :id
    end

    # One accepted email of a batch.
    class BatchEmail < Model
      attribute :id
    end

    # The ids of a batch, in the order sent.
    class SendBatchResponse < Model
      include Enumerable

      attribute :data, [BatchEmail]

      def each(&)
        return enum_for(:each) { data.size } unless block_given?

        data.each(&)
        self
      end

      def to_h
        Model.instance_method(:to_h).bind_call(self)
      end
    end

    EmailList = List.of(Email)
  end
end
