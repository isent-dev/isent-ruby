# frozen_string_literal: true

module Isent
  module Models
    # An inbound email without its content.
    class ReceivedEmail < Model
      attribute :object
      attribute :id
      attribute :direction
      attribute :domain_id
      attribute :from
      attribute :to
      attribute :subject
      attribute :envelope_recipient
      attribute :received_at
    end

    # An inbound attachment's metadata. An unavailable attachment may have no id.
    class ReceivedEmailAttachment < Model
      attribute :id
      attribute :filename
      attribute :content_type
      attribute :size
      attribute :content_id
      attribute :disposition
      attribute :available, :boolean
    end

    # A received email with its parsed body, headers and attachment metadata.
    class ReceivedEmailDetail < ReceivedEmail
      attribute :cc
      attribute :reply_to
      attribute :text, secret: true
      attribute :html, secret: true
      attribute :headers, :map, secret: true
      attribute :message_id
      attribute :in_reply_to
      attribute :error
      attribute :attachments, [ReceivedEmailAttachment]
    end

    ReceivedEmailList = List.of(ReceivedEmail)

    # A binary String with the HTTP status and headers available through last_response.
    class AttachmentDownload < String
      attr_reader :last_response

      def initialize(content, last_response)
        super(content.b)
        @last_response = last_response
      end

      def inspect
        "#<#{self.class.name} bytesize=#{bytesize}>"
      end
    end
  end
end
