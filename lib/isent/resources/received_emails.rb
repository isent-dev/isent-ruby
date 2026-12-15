# frozen_string_literal: true

module Isent
  module Resources
    # `client.received_emails` reads inbound emails and their attachments.
    class ReceivedEmails < Resource
      LIST_PARAMS = %i[limit after recipient query domain_id].freeze

      attr_reader :attachments

      def initialize(requester)
        super
        @attachments = ReceivedEmailAttachments.new(requester)
      end

      # One page of received emails matching the filters. `GET /received-emails`
      def list(request_options: nil, **query)
        request(:get, "/received-emails", Models::ReceivedEmailList, query: permit(query, LIST_PARAMS),
                                                                     request_options: request_options)
      end

      # A lazy Enumerator of matching emails, or yield each email to the block.
      def iterate(request_options: nil, **query, &)
        paginate("/received-emails", Models::ReceivedEmailList, permit(query, LIST_PARAMS), request_options, &)
      end

      # Read the parsed content and attachment metadata. `GET /received-emails/{id}`
      def get(id, request_options: nil)
        request(:get, path("received-emails", id), Models::ReceivedEmailDetail, request_options: request_options)
      end
    end

    # Attachments belonging to a received email.
    class ReceivedEmailAttachments < Resource
      # Return the file as a binary String. `GET /received-emails/{id}/attachments/{attachment_id}`
      def download(id, attachment_id, request_options: nil)
        url = path("received-emails", id, "attachments", attachment_id)
        content, response = @requester.request(:get, url, binary: true, options: Requester.options(request_options))
        Models::AttachmentDownload.new(content, response)
      end
    end
  end
end
